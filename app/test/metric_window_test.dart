import 'package:dockyard/core/models/metrics_sample.dart';
import 'package:dockyard/core/utils/metric_window.dart';
import 'package:flutter_test/flutter_test.dart';

MetricsSample _sample(DateTime timestamp, {double cpu = 0}) => MetricsSample(
  timestamp: timestamp,
  cpuPercent: cpu,
  cpuCount: 4,
  load1: 0,
  load5: 0,
  load15: 0,
  uptimeSeconds: 0,
  memory: const MemoryUsage(
    totalBytes: 0,
    usedBytes: 0,
    availableBytes: 0,
    percent: 0,
  ),
  disk: const DiskUsage(
    path: '/',
    totalBytes: 0,
    usedBytes: 0,
    freeBytes: 0,
    percent: 0,
  ),
);

void main() {
  group('windowSamples', () {
    final base = DateTime.utc(2026, 12, 1, 12);
    final history = [
      for (var i = 0; i < 10; i++)
        _sample(base.add(Duration(minutes: i)), cpu: i.toDouble()),
    ];

    test('keeps the whole history when no range is set', () {
      expect(windowSamples(history, null), same(history));
    });

    test('cuts from the newest sample, not the wall clock', () {
      final window = windowSamples(history, const Duration(minutes: 3));
      expect(window, hasLength(4));
      expect(window.first.cpuPercent, 6);
      expect(window.last.cpuPercent, 9);
    });

    test('handles empty history and windows larger than the data', () {
      expect(windowSamples(const [], const Duration(minutes: 5)), isEmpty);
      expect(
        windowSamples(history, const Duration(days: 1)),
        hasLength(history.length),
      );
    });
  });

  group('ValueSummary', () {
    test('computes min, average, and max', () {
      final summary = ValueSummary.from([4, 8, 6]);
      expect(summary, isNotNull);
      expect(summary!.min, 4);
      expect(summary.avg, closeTo(6, 1e-9));
      expect(summary.max, 8);
    });

    test('ignores non-finite values and empty input', () {
      final summary = ValueSummary.from([double.nan, 2, double.infinity]);
      expect(summary!.min, 2);
      expect(summary.max, 2);
      expect(ValueSummary.from(const []), isNull);
      expect(ValueSummary.from([double.nan]), isNull);
    });
  });
}
