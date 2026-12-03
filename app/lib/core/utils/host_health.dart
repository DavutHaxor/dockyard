import 'formatters.dart';

/// Overall health derived from the latest host metrics and container states.
enum HostHealth { healthy, warning, critical }

class HostHealthAssessment {
  const HostHealthAssessment({required this.level, required this.reasons});

  final HostHealth level;

  /// Human-readable reasons for a warning or critical state.
  final List<String> reasons;

  bool get isHealthy => level == HostHealth.healthy;
}

const double hostHealthWarningThreshold = 75;
const double hostHealthCriticalThreshold = 90;

HostHealthAssessment assessHostHealth({
  required double cpuPercent,
  required double memoryPercent,
  required double diskPercent,
  required int stoppedContainers,
  double warningThreshold = hostHealthWarningThreshold,
  double criticalThreshold = hostHealthCriticalThreshold,
}) {
  assert(warningThreshold < criticalThreshold);

  final metrics = [
    ('CPU', cpuPercent),
    ('Memory', memoryPercent),
    ('Disk', diskPercent),
  ];

  final critical = <String>[];
  final warning = <String>[];
  for (final (name, value) in metrics) {
    if (!value.isFinite) continue;
    if (value >= criticalThreshold) {
      critical.add('$name at ${formatPercent(value)}');
    } else if (value >= warningThreshold) {
      warning.add('$name at ${formatPercent(value)}');
    }
  }

  final reasons = <String>[...critical, ...warning];
  if (stoppedContainers > 0) {
    reasons.add(
      '$stoppedContainers '
      '${stoppedContainers == 1 ? 'container' : 'containers'} stopped',
    );
  }

  final level = critical.isNotEmpty
      ? HostHealth.critical
      : warning.isNotEmpty || stoppedContainers > 0
      ? HostHealth.warning
      : HostHealth.healthy;

  return HostHealthAssessment(
    level: level,
    reasons: List.unmodifiable(reasons),
  );
}
