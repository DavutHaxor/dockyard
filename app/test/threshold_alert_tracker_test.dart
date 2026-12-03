import 'package:dockyard/core/models/activity.dart';
import 'package:dockyard/core/models/metrics_sample.dart';
import 'package:dockyard/core/state/threshold_alert_tracker.dart';
import 'package:flutter_test/flutter_test.dart';

MetricsSample _sample({
  required DateTime timestamp,
  double cpu = 0,
  double memory = 0,
  double disk = 0,
}) => MetricsSample(
  timestamp: timestamp,
  cpuPercent: cpu,
  cpuCount: 4,
  load1: 0,
  load5: 0,
  load15: 0,
  uptimeSeconds: 100,
  memory: MemoryUsage(
    totalBytes: 100,
    usedBytes: memory.toInt(),
    availableBytes: 100 - memory.toInt(),
    percent: memory,
  ),
  disk: DiskUsage(
    path: '/',
    totalBytes: 100,
    usedBytes: disk.toInt(),
    freeBytes: 100 - disk.toInt(),
    percent: disk,
  ),
);

void main() {
  test('records threshold entry and escalation, not every sample', () {
    final tracker = ThresholdAlertTracker(
      warningThreshold: 75,
      criticalThreshold: 90,
    );
    final now = DateTime.utc(2026, 12, 3);

    expect(tracker.evaluate(_sample(timestamp: now, cpu: 74)), isEmpty);
    final warning = tracker.evaluate(
      _sample(timestamp: now.add(const Duration(seconds: 1)), cpu: 75),
    );
    expect(warning, hasLength(1));
    expect(warning.single.severity, AlertSeverity.warning);
    expect(warning.single.threshold, 75);

    expect(
      tracker.evaluate(
        _sample(timestamp: now.add(const Duration(seconds: 2)), cpu: 80),
      ),
      isEmpty,
    );

    final critical = tracker.evaluate(
      _sample(timestamp: now.add(const Duration(seconds: 3)), cpu: 90),
    );
    expect(critical, hasLength(1));
    expect(critical.single.severity, AlertSeverity.critical);
    expect(critical.single.threshold, 90);

    expect(
      tracker.evaluate(
        _sample(timestamp: now.add(const Duration(seconds: 4)), cpu: 70),
      ),
      isEmpty,
    );
    expect(
      tracker.evaluate(
        _sample(timestamp: now.add(const Duration(seconds: 5)), cpu: 75),
      ),
      hasLength(1),
    );
  });

  test('records memory and disk threshold crossings independently', () {
    final tracker = ThresholdAlertTracker(
      warningThreshold: 75,
      criticalThreshold: 90,
    );

    final alerts = tracker.evaluate(
      _sample(timestamp: DateTime.utc(2026, 12, 3), memory: 76, disk: 95),
    );

    expect(alerts.map((alert) => (alert.metric, alert.severity)), [
      ('Memory', AlertSeverity.warning),
      ('Disk', AlertSeverity.critical),
    ]);
  });
}
