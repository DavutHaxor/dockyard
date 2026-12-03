import '../models/activity.dart';
import '../models/metrics_sample.dart';

class ThresholdAlertTracker {
  ThresholdAlertTracker({
    required this.warningThreshold,
    required this.criticalThreshold,
  });

  double warningThreshold;
  double criticalThreshold;
  final Map<String, int> _levels = {};

  void updateThresholds({
    required double warningThreshold,
    required double criticalThreshold,
  }) {
    this.warningThreshold = warningThreshold;
    this.criticalThreshold = criticalThreshold;
  }

  List<ThresholdAlert> evaluate(MetricsSample sample) {
    final alerts = <ThresholdAlert>[];
    final values = {
      'CPU': sample.cpuPercent,
      'Memory': sample.memory.percent,
      'Disk': sample.disk.percent,
    };

    for (final entry in values.entries) {
      final value = entry.value;
      final level = !value.isFinite
          ? 0
          : value >= criticalThreshold
          ? 2
          : value >= warningThreshold
          ? 1
          : 0;
      final previous = _levels[entry.key] ?? 0;
      _levels[entry.key] = level;
      if (level <= previous) continue;

      alerts.add(
        ThresholdAlert(
          id: '${sample.timestamp.microsecondsSinceEpoch}:${entry.key}:$level',
          timestamp: sample.timestamp,
          metric: entry.key,
          severity: level == 2 ? AlertSeverity.critical : AlertSeverity.warning,
          value: value,
          threshold: level == 2 ? criticalThreshold : warningThreshold,
        ),
      );
    }

    return List.unmodifiable(alerts);
  }
}
