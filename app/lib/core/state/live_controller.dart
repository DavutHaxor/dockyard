import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../config/session_controller.dart';
import '../config/debug_options.dart';
import '../config/settings.dart';
import '../models/activity.dart';
import '../models/container.dart';
import '../models/container_stats.dart';
import '../models/container_stats_sample.dart';
import '../models/host_process.dart';
import '../models/metrics_sample.dart';
import '../network/api_client.dart';
import '../network/api_exception.dart';
import '../utils/formatters.dart';
import 'threshold_alert_tracker.dart';
import 'live_state.dart';
import 'fake_live_controller.dart';

/// Owns the live WebSocket connection plus the latest metric window and
/// container list. One instance exists per configured server/token pair.
class LiveController extends StateNotifier<LiveState> {
  LiveController(
    ApiClient api,
    DockyardSettings settings, {
    LiveState? initialState,
  }) : _api = api,
       _settings = settings,
       _thresholdTracker = ThresholdAlertTracker(
         warningThreshold: settings.warningThreshold,
         criticalThreshold: settings.criticalThreshold,
       ),
       super(
         initialState ??
             LiveState(
               configured: settings.isConfigured,
               status: settings.isConfigured
                   ? LiveStatus.connecting
                   : LiveStatus.disabled,
             ),
       );

  static const _maxHistory = 300;
  static const _maxEvents = 500;

  final ApiClient _api;
  final DockyardSettings _settings;
  final ThresholdAlertTracker _thresholdTracker;

  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _subscription;
  Timer? _retryTimer;
  int _attempt = 0;
  int _generation = 0;
  bool _disposed = false;

  void start() {
    if (!_settings.isConfigured) return;
    unawaited(_connect());
  }

  Future<void> _connect() async {
    if (_disposed) return;

    final generation = ++_generation;
    _retryTimer?.cancel();
    _retryTimer = null;
    _closeSocket();

    _update(
      (current) => current.copyWith(
        configured: true,
        status: current.history.isEmpty
            ? LiveStatus.connecting
            : LiveStatus.reconnecting,
        clearMessage: true,
      ),
    );

    try {
      final token = await _api.sessionToken();
      if (_disposed || generation != _generation) return;

      final channel = IOWebSocketChannel.connect(
        _api.webSocketUri(),
        headers: {'Authorization': 'Bearer $token'},
      );
      await channel.ready.timeout(const Duration(seconds: 10));
      if (_disposed || generation != _generation) {
        unawaited(channel.sink.close());
        return;
      }

      _channel = channel;
      _subscription = channel.stream.listen(
        _handleMessage,
        onError: (Object error) {
          if (_channel == channel) _handleDisconnect(_humanize(error));
        },
        onDone: () {
          if (_channel == channel) _handleDisconnect('Connection closed.');
        },
        cancelOnError: false,
      );
    } catch (error) {
      if (_disposed || generation != _generation) return;
      _handleDisconnect(_humanize(error));
    }
  }

  /// Re-fetches the REST snapshot. Useful after container actions and from
  /// the refresh buttons. The WebSocket keeps running independently.
  Future<void> refresh() async {
    if (!_settings.isConfigured) return;

    try {
      List<DockerContainer>? containers;
      try {
        containers = await _api.listContainers();
      } on ApiException {
        // Docker may not be installed or reachable. Keep the WebSocket's
        // container list so metrics and processes can still refresh.
      }
      final history = await _api.metricsHistory();
      Map<String, ContainerStats>? stats;
      try {
        stats = _statsById(await _api.containerStats());
      } on ApiException {
        // The WebSocket remains the source of live stats.
      }
      List<HostProcess>? processes;
      try {
        processes = await _api.listProcesses();
      } on ApiException {
        // The WebSocket remains the source of live process data.
      }
      if (_disposed) return;

      final isLive = state.status == LiveStatus.live;
      _update(
        (current) => current.copyWith(
          configured: true,
          containers: containers ?? current.containers,
          history: history.isEmpty ? current.history : _capHistory(history),
          containerStats: stats ?? current.containerStats,
          containerStatsHistory: stats == null
              ? current.containerStatsHistory
              : _appendContainerStatsHistory(
                  current.containerStatsHistory,
                  stats,
                ),
          processes: processes ?? current.processes,
          lastUpdated: DateTime.now(),
          clearMessage: isLive,
        ),
      );

      if (state.status != LiveStatus.live && _retryTimer == null) {
        retry();
      }
    } catch (error) {
      if (_disposed) return;
      _update(
        (current) => current.copyWith(
          message: _humanize(error),
          status: current.status == LiveStatus.live
              ? LiveStatus.live
              : LiveStatus.error,
        ),
      );
      rethrow;
    }
  }

  /// Runs start/stop/restart and refreshes the list immediately. Throws
  /// [ApiException] so the page can surface the daemon's message.
  Future<void> performAction(String id, ContainerAction action) async {
    if (state.pendingActions.contains(id)) return;

    _update(
      (current) =>
          current.copyWith(pendingActions: {...current.pendingActions, id}),
    );

    try {
      await _api.containerAction(id, action);
      try {
        final containers = await _api.listContainers();
        if (!_disposed) {
          _update(
            (current) => current.copyWith(
              containers: containers,
              lastUpdated: DateTime.now(),
            ),
          );
        }
      } on ApiException {
        // The watcher/WebSocket will produce the next update.
      }
    } finally {
      if (!_disposed) {
        _update(
          (current) => current.copyWith(
            pendingActions: {...current.pendingActions}..remove(id),
          ),
        );
      }
    }
  }

  /// Drops the current socket and connects again with a fresh backoff.
  void retry() {
    if (!_settings.isConfigured || _disposed) return;
    _retryTimer?.cancel();
    _retryTimer = null;
    _attempt = 0;
    unawaited(_connect());
  }

  void updateThresholds({
    required double warningThreshold,
    required double criticalThreshold,
  }) {
    _thresholdTracker.updateThresholds(
      warningThreshold: warningThreshold,
      criticalThreshold: criticalThreshold,
    );
    final latest = state.latest;
    if (latest == null) return;

    final alerts = _thresholdTracker.evaluate(latest);
    if (alerts.isEmpty) return;
    _update(
      (current) => current.copyWith(
        events: _appendEvents(current.events, _eventsForAlerts(alerts)),
        alerts: _appendAlerts(current.alerts, alerts),
      ),
    );
  }

  void dismissAlert(String id) {
    _update(
      (current) => current.copyWith(
        alerts: List.unmodifiable(
          current.alerts.where((alert) => alert.id != id),
        ),
      ),
    );
  }

  void clearAlerts() {
    _update((current) => current.copyWith(alerts: const []));
  }

  void clearEvents() {
    _update((current) => current.copyWith(events: const []));
  }

  void _handleMessage(dynamic message) {
    if (_disposed) return;
    try {
      final raw = message is String
          ? message
          : utf8.decode(message as List<int>, allowMalformed: true);
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return;

      final type = decoded['type'];
      final data = decoded['data'];
      if (type == 'snapshot') {
        _applySnapshot(data);
      } else if (type == 'metrics' && data is Map<String, dynamic>) {
        _appendSample(MetricsSample.fromJson(data));
      } else if (type == 'containers') {
        _applyContainers(data);
      } else if (type == 'container_stats') {
        _applyContainerStats(data);
      } else if (type == 'processes') {
        _applyProcesses(data);
      } else if (type == 'container_event' && data is Map<String, dynamic>) {
        final event = ActivityEvent.fromContainerJson(data);
        if (event != null) {
          _update(
            (current) => current.copyWith(
              events: _appendEvents(current.events, [event]),
            ),
          );
        }
      }
    } catch (error) {
      // Ignore a malformed frame; the next snapshot re-syncs the client.
      debugPrint('Dockyard WebSocket frame ignored: $error');
    }
  }

  void _applySnapshot(dynamic data) {
    final map = data is Map<String, dynamic> ? data : const <String, dynamic>{};

    final history = <MetricsSample>[];
    final rawHistory = map['history'];
    if (rawHistory is List) {
      for (final item in rawHistory) {
        if (item is Map<String, dynamic>) {
          try {
            history.add(MetricsSample.fromJson(item));
          } catch (error) {
            debugPrint('Dockyard metric sample ignored: $error');
          }
        }
      }
    }

    final rawMetrics = map['metrics'];
    if (rawMetrics is Map<String, dynamic>) {
      final latest = MetricsSample.fromJson(rawMetrics);
      if (history.isEmpty || history.last.timestamp != latest.timestamp) {
        history.add(latest);
      }
    }

    final containerStats = _parseContainerStats(map['container_stats']);
    final processes = _parseProcesses(map['processes']);
    final alerts = history.isEmpty
        ? <ThresholdAlert>[]
        : _thresholdTracker.evaluate(history.last);
    _attempt = 0;
    _update(
      (current) => current.copyWith(
        configured: true,
        status: LiveStatus.live,
        clearMessage: true,
        history: _capHistory(history),
        containers: _parseContainers(map['containers']),
        containerStats: containerStats,
        containerStatsHistory: _appendContainerStatsHistory(
          current.containerStatsHistory,
          containerStats,
        ),
        processes: processes,
        events: _appendEvents(current.events, _eventsForAlerts(alerts)),
        alerts: _appendAlerts(current.alerts, alerts),
        lastUpdated: DateTime.now(),
      ),
    );
  }

  void _appendSample(MetricsSample sample) {
    _attempt = 0;
    final alerts = _thresholdTracker.evaluate(sample);
    _update(
      (current) => current.copyWith(
        configured: true,
        status: LiveStatus.live,
        clearMessage: true,
        history: _capHistory([...current.history, sample]),
        events: _appendEvents(current.events, _eventsForAlerts(alerts)),
        alerts: _appendAlerts(current.alerts, alerts),
        lastUpdated: DateTime.now(),
      ),
    );
  }

  List<ActivityEvent> _eventsForAlerts(List<ThresholdAlert> alerts) => [
    for (final alert in alerts)
      ActivityEvent(
        id: 'alert:${alert.id}',
        kind: alert.severity == AlertSeverity.critical
            ? ActivityEventKind.thresholdCritical
            : ActivityEventKind.thresholdWarning,
        timestamp: alert.timestamp,
        detail:
            '${alert.metric} reached ${formatPercent(alert.value)} '
            '(threshold ${formatPercent(alert.threshold)})',
      ),
  ];

  List<ActivityEvent> _appendEvents(
    List<ActivityEvent> current,
    Iterable<ActivityEvent> additions,
  ) {
    if (additions.isEmpty) return current;
    final seen = {for (final event in current) event.id};
    final result = [...current];
    for (final event in additions) {
      if (seen.add(event.id)) result.add(event);
    }
    if (result.length > _maxEvents) {
      result.removeRange(0, result.length - _maxEvents);
    }
    return List.unmodifiable(result);
  }

  List<ThresholdAlert> _appendAlerts(
    List<ThresholdAlert> current,
    Iterable<ThresholdAlert> additions,
  ) {
    if (additions.isEmpty) return current;
    final seen = {for (final alert in current) alert.id};
    final result = [...current];
    for (final alert in additions) {
      if (seen.add(alert.id)) result.add(alert);
    }
    return List.unmodifiable(result);
  }

  void _applyContainers(dynamic data) {
    _attempt = 0;
    _update(
      (current) => current.copyWith(
        configured: true,
        status: LiveStatus.live,
        clearMessage: true,
        containers: _parseContainers(data),
        lastUpdated: DateTime.now(),
      ),
    );
  }

  void _applyContainerStats(dynamic data) {
    _attempt = 0;
    final containerStats = _parseContainerStats(data);
    _update(
      (current) => current.copyWith(
        configured: true,
        status: LiveStatus.live,
        clearMessage: true,
        containerStats: containerStats,
        containerStatsHistory: _appendContainerStatsHistory(
          current.containerStatsHistory,
          containerStats,
        ),
        lastUpdated: DateTime.now(),
      ),
    );
  }

  void _applyProcesses(dynamic data) {
    _attempt = 0;
    final processes = _parseProcesses(data);
    _update(
      (current) => current.copyWith(
        configured: true,
        status: LiveStatus.live,
        clearMessage: true,
        processes: processes,
        lastUpdated: DateTime.now(),
      ),
    );
  }

  List<DockerContainer> _parseContainers(dynamic raw) {
    if (raw is! List) return const [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(DockerContainer.fromJson)
        .toList(growable: false);
  }

  Map<String, ContainerStats> _parseContainerStats(dynamic raw) {
    if (raw is! List) return const {};
    final stats = <String, ContainerStats>{};
    for (final item in raw) {
      if (item is! Map<String, dynamic>) continue;
      try {
        final sample = ContainerStats.fromJson(item);
        if (sample.containerId.isNotEmpty) {
          stats[sample.containerId] = sample;
        }
      } catch (error) {
        debugPrint('Dockyard container stats ignored: $error');
      }
    }
    return Map.unmodifiable(stats);
  }

  List<HostProcess> _parseProcesses(dynamic raw) {
    if (raw is! List) return const [];
    final processes = <HostProcess>[];
    for (final item in raw) {
      if (item is! Map<String, dynamic>) continue;
      try {
        processes.add(HostProcess.fromJson(item));
      } catch (error) {
        debugPrint('Dockyard process ignored: $error');
      }
    }
    return List.unmodifiable(processes);
  }

  Map<String, ContainerStats> _statsById(Iterable<ContainerStats> stats) =>
      Map.unmodifiable({
        for (final sample in stats) sample.containerId: sample,
      });

  ContainerStatsSample _aggregateContainerStats(
    Map<String, ContainerStats> stats,
  ) {
    var cpu = 0.0;
    var rx = 0.0;
    var tx = 0.0;
    DateTime? timestamp;
    for (final sample in stats.values) {
      cpu += sample.cpuPercent;
      rx += sample.networkRxBytesPerSecond;
      tx += sample.networkTxBytesPerSecond;
      if (timestamp == null || sample.timestamp.isAfter(timestamp)) {
        timestamp = sample.timestamp;
      }
    }
    return ContainerStatsSample(
      timestamp: timestamp ?? DateTime.now().toUtc(),
      cpuPercent: cpu,
      networkRxBytesPerSecond: rx,
      networkTxBytesPerSecond: tx,
    );
  }

  List<ContainerStatsSample> _capContainerStatsHistory(
    List<ContainerStatsSample> samples,
  ) {
    if (samples.length <= _maxHistory) return samples;
    return samples.sublist(samples.length - _maxHistory);
  }

  List<ContainerStatsSample> _appendContainerStatsHistory(
    List<ContainerStatsSample> history,
    Map<String, ContainerStats> stats,
  ) {
    if (stats.isEmpty) return history;
    final aggregate = _aggregateContainerStats(stats);
    if (history.isNotEmpty && history.last.timestamp == aggregate.timestamp) {
      return history;
    }
    return _capContainerStatsHistory([...history, aggregate]);
  }

  List<MetricsSample> _capHistory(List<MetricsSample> samples) {
    if (samples.length <= _maxHistory) return samples;
    return samples.sublist(samples.length - _maxHistory);
  }

  void _handleDisconnect(String message) {
    if (_disposed) return;
    _closeSocket();
    _scheduleReconnect(message);
  }

  void _scheduleReconnect(String message) {
    if (_disposed || _retryTimer != null) return;

    ActivityEvent? disconnected;
    if (state.status == LiveStatus.live) {
      final timestamp = DateTime.now().toUtc();
      disconnected = ActivityEvent(
        id: 'disconnect:${timestamp.microsecondsSinceEpoch}',
        kind: ActivityEventKind.daemonDisconnected,
        timestamp: timestamp,
        detail: message,
      );
    }
    _attempt = (_attempt + 1).clamp(1, 5);
    final delay = switch (_attempt) {
      1 => 2,
      2 => 4,
      3 => 8,
      4 => 16,
      _ => 30,
    };
    _update(
      (current) => current.copyWith(
        status: _attempt >= 3 ? LiveStatus.error : LiveStatus.reconnecting,
        message: message,
        events: disconnected == null
            ? current.events
            : _appendEvents(current.events, [disconnected]),
      ),
    );
    _retryTimer = Timer(Duration(seconds: delay), () {
      _retryTimer = null;
      unawaited(_connect());
    });
  }

  void _closeSocket() {
    final subscription = _subscription;
    _subscription = null;
    if (subscription != null) {
      unawaited(subscription.cancel());
    }
    final channel = _channel;
    _channel = null;
    if (channel != null) {
      unawaited(channel.sink.close());
    }
  }

  String _humanize(Object error) {
    if (error is ApiException) return error.message;
    if (error is TimeoutException) return 'Timed out waiting for the daemon.';
    return error.toString();
  }

  void _update(LiveState Function(LiveState current) change) {
    if (_disposed) return;
    state = change(state);
  }

  @override
  void dispose() {
    _disposed = true;
    _retryTimer?.cancel();
    _closeSocket();
    super.dispose();
  }
}

final apiClientProvider = Provider.autoDispose.family<ApiClient, String>((
  ref,
  sessionId,
) {
  final connection = ref.watch(
    sessionSettingsProvider(sessionId)
        .select((s) => (s.normalizedServerUrl, s.adminToken)),
  );
  final client = ApiClient(
    settings: DockyardSettings(
      serverUrl: connection.$1,
      adminToken: connection.$2,
    ),
  );
  ref.onDispose(client.close);
  return client;
});

final liveControllerProvider = StateNotifierProvider.autoDispose
    .family<LiveController, LiveState, String>((ref, sessionId) {
      final connection = ref.watch(
        sessionSettingsProvider(sessionId)
            .select((s) => (s.normalizedServerUrl, s.adminToken)),
      );
      final settings = DockyardSettings(
        serverUrl: connection.$1,
        adminToken: connection.$2,
        warningThreshold: ref.read(
          sessionSettingsProvider(sessionId)
              .select((settings) => settings.warningThreshold),
        ),
        criticalThreshold: ref.read(
          sessionSettingsProvider(sessionId)
              .select((settings) => settings.criticalThreshold),
        ),
      );
      final fakeApi = ref.watch(fakeApiProvider);
      final ApiClient api;
      final LiveController controller;
      if (fakeApi) {
        api = ApiClient(settings: settings);
        ref.onDispose(api.close);
        controller = FakeLiveController(api, settings);
      } else {
        api = ref.watch(apiClientProvider(sessionId));
        controller = LiveController(api, settings);
      }
      ref.listen(
        sessionSettingsProvider(sessionId).select(
          (settings) => (settings.warningThreshold, settings.criticalThreshold),
        ),
        (_, thresholds) => controller.updateThresholds(
          warningThreshold: thresholds.$1,
          criticalThreshold: thresholds.$2,
        ),
      );
      controller.start();
      return controller;
    });
