import '../models/container.dart';
import '../models/container_stats.dart';
import '../models/container_stats_sample.dart';
import '../models/activity.dart';
import '../models/host_process.dart';
import '../models/metrics_sample.dart';

enum LiveStatus { disabled, connecting, live, reconnecting, error }

class LiveState {
  const LiveState({
    required this.configured,
    required this.status,
    this.message,
    this.history = const [],
    this.containers = const [],
    this.containerStats = const {},
    this.containerStatsHistory = const [],
    this.processes = const [],
    this.events = const [],
    this.alerts = const [],
    this.pendingActions = const {},
    this.lastUpdated,
  });

  final bool configured;
  final LiveStatus status;
  final String? message;
  final List<MetricsSample> history;
  final List<DockerContainer> containers;
  final Map<String, ContainerStats> containerStats;
  final List<ContainerStatsSample> containerStatsHistory;
  final List<HostProcess> processes;
  final List<ActivityEvent> events;
  final List<ThresholdAlert> alerts;
  final Set<String> pendingActions;
  final DateTime? lastUpdated;

  MetricsSample? get latest => history.isEmpty ? null : history.last;

  ContainerStats? statsFor(String containerId) => containerStats[containerId];

  List<double> get cpuHistory =>
      history.map((sample) => sample.cpuPercent).toList(growable: false);

  List<double> get memoryHistory =>
      history.map((sample) => sample.memory.percent).toList(growable: false);

  List<double> get diskHistory =>
      history.map((sample) => sample.disk.percent).toList(growable: false);

  int get runningContainers =>
      containers.where((container) => container.isRunning).length;

  LiveState copyWith({
    bool? configured,
    LiveStatus? status,
    String? message,
    bool clearMessage = false,
    List<MetricsSample>? history,
    List<DockerContainer>? containers,
    Map<String, ContainerStats>? containerStats,
    List<ContainerStatsSample>? containerStatsHistory,
    List<HostProcess>? processes,
    List<ActivityEvent>? events,
    List<ThresholdAlert>? alerts,
    Set<String>? pendingActions,
    DateTime? lastUpdated,
  }) => LiveState(
    configured: configured ?? this.configured,
    status: status ?? this.status,
    message: clearMessage ? null : (message ?? this.message),
    history: history ?? this.history,
    containers: containers ?? this.containers,
    containerStats: containerStats ?? this.containerStats,
    containerStatsHistory: containerStatsHistory ?? this.containerStatsHistory,
    processes: processes ?? this.processes,
    events: events ?? this.events,
    alerts: alerts ?? this.alerts,
    pendingActions: pendingActions ?? this.pendingActions,
    lastUpdated: lastUpdated ?? this.lastUpdated,
  );
}
