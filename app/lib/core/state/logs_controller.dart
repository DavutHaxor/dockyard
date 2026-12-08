import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/debug_options.dart';
import '../config/session_controller.dart';
import '../models/container_log_line.dart';
import '../network/api_client.dart';
import '../network/api_exception.dart';
import 'live_controller.dart';

enum LogsStatus { idle, connecting, streaming, ended, reconnecting, error }

class LogsState {
  const LogsState({
    required this.follow,
    this.status = LogsStatus.idle,
    this.lines = const [],
    this.message,
  });

  final bool follow;
  final LogsStatus status;
  final List<ContainerLogLine> lines;
  final String? message;

  LogsState copyWith({
    LogsStatus? status,
    List<ContainerLogLine>? lines,
    String? message,
    bool clearMessage = false,
  }) => LogsState(
    follow: follow,
    status: status ?? this.status,
    lines: lines ?? this.lines,
    message: clearMessage ? null : (message ?? this.message),
  );
}

/// Streams one container's logs. Running containers follow new output and
/// reconnect after a drop; stopped containers fetch a one-off snapshot.
class LogsController extends StateNotifier<LogsState> {
  LogsController(
    this._api,
    this.containerId, {
    required bool follow,
    LogsState? initialState,
  }) : super(initialState ?? LogsState(follow: follow));

  static const _maxLines = 2000;
  static const _tail = 300;

  final ApiClient _api;
  final String containerId;

  StreamSubscription<ContainerLogLine>? _subscription;
  Timer? _retryTimer;
  int _attempt = 0;
  int _generation = 0;
  bool _disposed = false;
  final Set<String> _seen = {};

  void start() {
    unawaited(_connect());
  }

  Future<void> _connect() async {
    if (_disposed) return;
    final generation = ++_generation;

    _retryTimer?.cancel();
    _retryTimer = null;
    await _subscription?.cancel();
    _subscription = null;
    if (_disposed || generation != _generation) return;

    _update(
      state.copyWith(
        status: state.lines.isEmpty
            ? LogsStatus.connecting
            : LogsStatus.reconnecting,
        clearMessage: true,
      ),
    );

    _subscription = _api
        .streamLogs(containerId, tail: _tail, follow: state.follow)
        .listen(
          (line) {
            if (!_disposed && generation == _generation) _append(line);
          },
          onError: (Object error) {
            if (!_disposed && generation == _generation) {
              _handleDisconnect(_humanize(error));
            }
          },
          onDone: () {
            if (!_disposed && generation == _generation) {
              _handleDisconnect(null);
            }
          },
          cancelOnError: false,
        );
  }

  void retry() {
    if (_disposed) return;
    _attempt = 0;
    unawaited(_connect());
  }

  void clear() {
    _seen.clear();
    _update(
      state.copyWith(
        lines: const [],
        status: state.follow ? state.status : LogsStatus.idle,
        clearMessage: true,
      ),
    );
  }

  void _append(ContainerLogLine line) {
    if (_disposed) return;

    final key = _keyFor(line);
    if (key != null && !_seen.add(key)) return;

    _attempt = 0;
    final lines = [...state.lines, line];
    final capped = lines.length <= _maxLines
        ? lines
        : lines.sublist(lines.length - _maxLines);
    if (capped.length < lines.length) {
      for (final removed in lines.take(lines.length - capped.length)) {
        final removedKey = _keyFor(removed);
        if (removedKey != null) _seen.remove(removedKey);
      }
    }

    _update(
      state.copyWith(
        status: LogsStatus.streaming,
        clearMessage: true,
        lines: capped,
      ),
    );
  }

  String? _keyFor(ContainerLogLine line) {
    final timestamp = line.timestamp;
    return timestamp == null
        ? null
        : '$timestamp|${line.stream}|${line.message}';
  }

  void _handleDisconnect(String? message) {
    if (_disposed) return;
    _subscription = null;

    if (!state.follow) {
      _update(
        state.copyWith(
          status: message == null ? LogsStatus.ended : LogsStatus.error,
          message: message,
          clearMessage: message == null,
        ),
      );
      return;
    }

    _scheduleReconnect(message);
  }

  void _scheduleReconnect(String? message) {
    if (_disposed || _retryTimer != null) return;

    _attempt = (_attempt + 1).clamp(1, 5);
    final delay = switch (_attempt) {
      1 => 2,
      2 => 4,
      3 => 8,
      4 => 16,
      _ => 30,
    };
    _update(
      state.copyWith(
        status: _attempt >= 3 ? LogsStatus.error : LogsStatus.reconnecting,
        message: message,
        clearMessage: message == null,
      ),
    );
    _retryTimer = Timer(Duration(seconds: delay), () {
      _retryTimer = null;
      unawaited(_connect());
    });
  }

  String _humanize(Object error) {
    if (error is ApiException) return error.message;
    if (error is TimeoutException) return 'Timed out waiting for the daemon.';
    return error.toString();
  }

  void _update(LogsState next) {
    if (_disposed) return;
    state = next;
  }

  @override
  void dispose() {
    _disposed = true;
    _retryTimer?.cancel();
    unawaited(_subscription?.cancel());
    super.dispose();
  }
}

typedef LogsRequest = ({String sessionId, String containerId, bool follow});

final logsControllerProvider = StateNotifierProvider.autoDispose
    .family<LogsController, LogsState, LogsRequest>((ref, request) {
      final settings = ref.watch(sessionSettingsProvider(request.sessionId));
      final LogsController controller;
      if (ref.watch(fakeApiProvider)) {
        final api = ApiClient(settings: settings);
        ref.onDispose(api.close);
        controller = FakeLogsController(
          api,
          request.containerId,
          follow: request.follow,
        );
      } else {
        controller = LogsController(
          ref.watch(apiClientProvider(request.sessionId)),
          request.containerId,
          follow: request.follow,
        );
      }
      controller.start();
      return controller;
    });

class FakeLogsController extends LogsController {
  static final _fixedNow = DateTime.utc(2025, 1, 1, 12);

  FakeLogsController(super.api, super.containerId, {required super.follow});

  @override
  void start() {
    state = state.copyWith(
      status: state.follow ? LogsStatus.streaming : LogsStatus.ended,
      lines: [
        for (var index = 0; index < 12; index++)
          ContainerLogLine(
            stream: index == 8 ? 'stderr' : 'stdout',
            message: index == 8
                ? 'Retrying connection to upstream service'
                : '[$containerId] request completed with status 200',
            timestamp: _fixedNow
                .subtract(Duration(seconds: (11 - index) * 9))
                .toIso8601String(),
          ),
      ],
    );
  }

  @override
  void retry() => start();
}

final selectedLogContainerProvider = StateProvider.family<String?, String>(
  (ref, sessionId) => null,
);
