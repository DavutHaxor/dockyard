import '../models/metrics_sample.dart';

/// Returns the samples that fall within [range] of the newest sample.
///
/// A null [range] keeps the whole history. The newest sample is used as the
/// reference instead of the wall clock so the window stays stable when the
/// daemon and client clocks drift apart.
List<MetricsSample> windowSamples(
  List<MetricsSample> history,
  Duration? range,
) => windowSamplesBy(history, range, (sample) => sample.timestamp);

List<T> windowSamplesBy<T>(
  List<T> history,
  Duration? range,
  DateTime Function(T) timestamp,
) {
  if (range == null || history.isEmpty) return history;

  final cutoff = timestamp(history.last).subtract(range);
  return history
      .where((sample) => !timestamp(sample).isBefore(cutoff))
      .toList(growable: false);
}

/// Minimum, average, and maximum for a set of values.
class ValueSummary {
  const ValueSummary({required this.min, required this.avg, required this.max});

  final double min;
  final double avg;
  final double max;

  /// Returns null when there is no finite value to summarize.
  static ValueSummary? from(Iterable<double> values) {
    var min = double.infinity;
    var max = double.negativeInfinity;
    var sum = 0.0;
    var count = 0;

    for (final value in values) {
      if (!value.isFinite) continue;
      if (value < min) min = value;
      if (value > max) max = value;
      sum += value;
      count++;
    }

    if (count == 0) return null;
    return ValueSummary(min: min, avg: sum / count, max: max);
  }
}
