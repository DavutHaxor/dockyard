import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/config/session_controller.dart';
import '../../../core/models/container_stats_sample.dart';
import '../../../core/models/metrics_sample.dart';
import '../../../core/state/live_controller.dart';
import '../../../core/state/live_state.dart';
import '../../../core/state/navigation.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/metric_window.dart';
import '../../../shared/widgets/app_snack_bar.dart';
import '../../../shared/widgets/connection_banner.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/page_scaffold.dart';
import '../../../shared/widgets/sparkline.dart';

enum _MetricRange {
  oneMinute('1m', Duration(minutes: 1)),
  fiveMinutes('5m', Duration(minutes: 5)),
  tenMinutes('10m', Duration(minutes: 10)),
  all('All', null);

  const _MetricRange(this.label, this.duration);

  final String label;
  final Duration? duration;
}

class MetricsPage extends ConsumerStatefulWidget {
  const MetricsPage({super.key});

  @override
  ConsumerState<MetricsPage> createState() => _MetricsPageState();
}

class _MetricsPageState extends ConsumerState<MetricsPage> {
  _MetricRange _range = _MetricRange.all;

  @override
  Widget build(BuildContext context) {
    final sessionId = ref.watch(activeSessionIdProvider);
    final settings = ref.watch(activeSettingsProvider);

    if (!settings.isConfigured) {
      return PageScaffold(
        title: 'Metrics',
        subtitle: 'CPU, memory, disk, and load for the daemon host.',
        child: EmptyState(
          icon: Icons.insights_outlined,
          title: 'No metrics yet',
          message:
              'Connect Dockyard to your daemon to stream host metrics in '
              'real time.',
          action: FilledButton.icon(
            onPressed: () =>
                ref.read(selectedSectionProvider(sessionId).notifier).state =
                    AppSection.settings,
            icon: const Icon(Icons.tune_rounded),
            label: const Text('Open settings'),
          ),
        ),
      );
    }

    final live = ref.watch(liveControllerProvider(sessionId));
    final latest = live.latest;
    final window = windowSamples(live.history, _range.duration);
    final visibleLatest = window.isEmpty ? latest : window.last;
    final containerWindow = windowSamplesBy(
      live.containerStatsHistory,
      _range.duration,
      (sample) => sample.timestamp,
    );

    return PageScaffold(
      title: 'Metrics',
      subtitle: visibleLatest == null
          ? settings.endpointLabel
          : '${window.length}-sample window · ${settings.endpointLabel}',
      actions: [
        IconButton.outlined(
          tooltip: 'Refresh',
          onPressed: () => _refresh(context, ref),
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
      child: latest == null
          ? switch (live.status) {
              LiveStatus.error || LiveStatus.reconnecting => Column(
                children: [
                  ConnectionBanner(
                    status: live.status,
                    message: live.message,
                    onRetry: ref
                        .read(liveControllerProvider(sessionId).notifier)
                        .retry,
                  ),
                  Expanded(
                    child: EmptyState(
                      icon: Icons.timeline_rounded,
                      title: 'No samples collected',
                      message:
                          live.message ??
                          'The daemon has not produced a metrics sample yet.',
                      action: OutlinedButton.icon(
                        onPressed: ref
                            .read(liveControllerProvider(sessionId).notifier)
                            .retry,
                        icon: const Icon(Icons.sync_rounded),
                        label: const Text('Reconnect'),
                      ),
                    ),
                  ),
                ],
              ),
              _ => const Center(
                child: SizedBox(
                  width: 28,
                  height: 28,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                ),
              ),
            }
          : SingleChildScrollView(
              padding: const EdgeInsets.only(bottom: 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (live.status == LiveStatus.error ||
                      live.status == LiveStatus.reconnecting)
                    ConnectionBanner(
                      status: live.status,
                      message: live.message,
                      onRetry: ref
                          .read(liveControllerProvider(sessionId).notifier)
                          .retry,
                    ),
                  const _SectionHeader(title: 'Trends'),
                  const SizedBox(height: 12),
                  _TimeRangeSelector(
                    selected: _range,
                    onChanged: (range) => setState(() => _range = range),
                  ),
                  const SizedBox(height: 12),
                  _ChartsGrid(
                    sample: visibleLatest!,
                    samples: window,
                    containerSamples: containerWindow,
                    containerCount: live.containerStats.length,
                  ),
                  const SizedBox(height: 28),
                  const _SectionHeader(title: 'System details'),
                  const SizedBox(height: 12),
                  _DetailsCard(
                    sample: visibleLatest,
                    samples: window,
                    lastUpdated: live.lastUpdated,
                  ),
                ],
              ),
            ),
    );
  }

  Future<void> _refresh(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final theme = Theme.of(context);
    final sessionId = ref.read(activeSessionIdProvider);
    try {
      await ref.read(liveControllerProvider(sessionId).notifier).refresh();
    } catch (_) {
      AppSnackBar.show(
        messenger,
        theme,
        kind: AppSnackKind.error,
        message: 'Couldn’t refresh metrics',
      );
    }
  }
}

class _TimeRangeSelector extends StatelessWidget {
  const _TimeRangeSelector({required this.selected, required this.onChanged});

  final _MetricRange selected;
  final ValueChanged<_MetricRange> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          'Window',
          style: theme.textTheme.labelMedium?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
        for (final range in _MetricRange.values)
          ChoiceChip(
            label: Text(range.label),
            selected: selected == range,
            onSelected: (_) => onChanged(range),
            showCheckmark: false,
            visualDensity: VisualDensity.compact,
          ),
      ],
    );
  }
}

class _ChartsGrid extends StatelessWidget {
  const _ChartsGrid({
    required this.sample,
    required this.samples,
    required this.containerSamples,
    required this.containerCount,
  });

  final MetricsSample sample;
  final List<MetricsSample> samples;
  final List<ContainerStatsSample> containerSamples;
  final int containerCount;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 980
            ? 3
            : constraints.maxWidth >= 620
            ? 2
            : 1;
        const spacing = 12.0;
        final width =
            (constraints.maxWidth - spacing * (columns - 1)) / columns;

        Widget chart({
          required String title,
          required IconData icon,
          required Color color,
          required double value,
          required String detail,
          required List<double> values,
          required List<DateTime> timestamps,
          String Function(double) formatValue = formatPercent,
          double minY = 0,
          double maxY = 100,
        }) => SizedBox(
          width: width,
          child: _ChartCard(
            title: title,
            icon: icon,
            color: color,
            value: value,
            detail: detail,
            values: values,
            timestamps: timestamps,
            formatValue: formatValue,
            minY: minY,
            maxY: maxY,
          ),
        );

        final containerCpu = [
          for (final item in containerSamples) item.cpuPercent,
        ];
        final containerRx = [
          for (final item in containerSamples) item.networkRxBytesPerSecond,
        ];
        final containerTx = [
          for (final item in containerSamples) item.networkTxBytesPerSecond,
        ];
        final sampleTimestamps = [for (final item in samples) item.timestamp];
        final containerTimestamps = [
          for (final item in containerSamples) item.timestamp,
        ];
        final latestContainer = containerSamples.isEmpty
            ? null
            : containerSamples.last;
        final containerDetail = containerCount == 1
            ? '1 container reporting'
            : '$containerCount containers reporting';

        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            chart(
              title: 'CPU usage',
              icon: Icons.memory_rounded,
              color: scheme.primary,
              value: sample.cpuPercent,
              detail:
                  '${sample.cpuCount} cores · '
                  '${formatLoad(sample.load1)} load (1m)',
              values: [for (final item in samples) item.cpuPercent],
              timestamps: sampleTimestamps,
            ),
            chart(
              title: 'Memory usage',
              icon: Icons.developer_board_rounded,
              color: scheme.tertiary,
              value: sample.memory.percent,
              detail:
                  '${formatBytes(sample.memory.usedBytes)} used · '
                  '${formatBytes(sample.memory.totalBytes)} total',
              values: [for (final item in samples) item.memory.percent],
              timestamps: sampleTimestamps,
            ),
            chart(
              title: 'Disk usage',
              icon: Icons.storage_rounded,
              color: scheme.secondary,
              value: sample.disk.percent,
              detail:
                  '${formatBytes(sample.disk.usedBytes)} used on '
                  '${sample.disk.path}',
              values: [for (final item in samples) item.disk.percent],
              timestamps: sampleTimestamps,
            ),
            chart(
              title: 'Container CPU',
              icon: Icons.speed_rounded,
              color: scheme.primary,
              value: latestContainer?.cpuPercent ?? 0,
              detail: containerDetail,
              values: containerCpu,
              timestamps: containerTimestamps,
              maxY: _dynamicMax(containerCpu, floor: 100),
            ),
            chart(
              title: 'Network RX',
              icon: Icons.arrow_downward_rounded,
              color: scheme.secondary,
              value: latestContainer?.networkRxBytesPerSecond ?? 0,
              detail: containerDetail,
              values: containerRx,
              timestamps: containerTimestamps,
              formatValue: formatBytesPerSecond,
              maxY: _dynamicMax(containerRx),
            ),
            chart(
              title: 'Network TX',
              icon: Icons.arrow_upward_rounded,
              color: scheme.tertiary,
              value: latestContainer?.networkTxBytesPerSecond ?? 0,
              detail: containerDetail,
              values: containerTx,
              timestamps: containerTimestamps,
              formatValue: formatBytesPerSecond,
              maxY: _dynamicMax(containerTx),
            ),
          ],
        );
      },
    );
  }

  static double _dynamicMax(List<double> values, {double floor = 1}) {
    var maxValue = floor;
    for (final value in values) {
      if (value.isFinite && value > maxValue) maxValue = value;
    }
    return maxValue <= floor ? floor : maxValue * 1.1;
  }
}

class _ChartCard extends StatelessWidget {
  const _ChartCard({
    required this.title,
    required this.icon,
    required this.color,
    required this.value,
    required this.detail,
    required this.values,
    required this.timestamps,
    this.formatValue = formatPercent,
    this.minY = 0,
    this.maxY = 100,
  });

  final String title;
  final IconData icon;
  final Color color;
  final double value;
  final String detail;
  final List<double> values;
  final List<DateTime> timestamps;
  final String Function(double) formatValue;
  final double minY;
  final double maxY;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final summary = ValueSummary.from(values);

    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.55)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 18, color: color),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                Text(
                  formatValue(value),
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.4,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              detail,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            Sparkline(
              values: values,
              timestamps: timestamps,
              formatValue: formatValue,
              color: color,
              height: 108,
              strokeWidth: 2,
              minY: minY,
              maxY: maxY,
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _ChartStat(
                    label: 'Min',
                    value: summary == null ? '—' : formatValue(summary.min),
                  ),
                ),
                Expanded(
                  child: _ChartStat(
                    label: 'Avg',
                    value: summary == null ? '—' : formatValue(summary.avg),
                  ),
                ),
                Expanded(
                  child: _ChartStat(
                    label: 'Max',
                    value: summary == null ? '—' : formatValue(summary.max),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              values.isEmpty
                  ? 'No samples'
                  : '${values.length} samples in window',
              style: theme.textTheme.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChartStat extends StatelessWidget {
  const _ChartStat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

class _DetailsCard extends StatelessWidget {
  const _DetailsCard({
    required this.sample,
    required this.samples,
    required this.lastUpdated,
  });

  final MetricsSample sample;
  final List<MetricsSample> samples;
  final DateTime? lastUpdated;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final oldest = samples.isEmpty ? null : samples.first.timestamp;

    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = _columnsFor(constraints.maxWidth);
        const spacing = 32.0;
        const padding = 20.0;
        final available = constraints.maxWidth - padding * 2;
        final itemWidth =
            (available - spacing * (columns - 1)) / columns - 0.01;

        return SizedBox(
          width: double.infinity,
          child: Card(
            margin: EdgeInsets.zero,
            elevation: 0,
            color: scheme.surfaceContainerLow,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: BorderSide(
                color: scheme.outlineVariant.withValues(alpha: 0.55),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(padding),
              child: Wrap(
                spacing: spacing,
                runSpacing: 20,
                children: [
                  _Detail(
                    width: itemWidth,
                    label: 'Uptime',
                    value: formatUptime(sample.uptimeSeconds),
                  ),
                  _Detail(
                    width: itemWidth,
                    label: 'CPU cores',
                    value: '${sample.cpuCount}',
                  ),
                  _Detail(
                    width: itemWidth,
                    label: 'Load average',
                    value:
                        '${formatLoad(sample.load1)} · '
                        '${formatLoad(sample.load5)} · '
                        '${formatLoad(sample.load15)}',
                  ),
                  _Detail(
                    width: itemWidth,
                    label: 'Memory used',
                    value:
                        '${formatBytes(sample.memory.usedBytes)} / '
                        '${formatBytes(sample.memory.totalBytes)}',
                  ),
                  _Detail(
                    width: itemWidth,
                    label: 'Memory available',
                    value: formatBytes(sample.memory.availableBytes),
                  ),
                  _Detail(
                    width: itemWidth,
                    label: 'Disk used',
                    value:
                        '${formatBytes(sample.disk.usedBytes)} / '
                        '${formatBytes(sample.disk.totalBytes)}',
                  ),
                  _Detail(
                    width: itemWidth,
                    label: 'Disk free',
                    value: formatBytes(sample.disk.freeBytes),
                  ),
                  _Detail(
                    width: itemWidth,
                    label: 'Filesystem',
                    value: sample.disk.path,
                  ),
                  _Detail(
                    width: itemWidth,
                    label: 'Latest sample',
                    value: formatClock(sample.timestamp),
                  ),
                  _Detail(
                    width: itemWidth,
                    label: 'Oldest in window',
                    value: formatClock(oldest),
                  ),
                  _Detail(
                    width: itemWidth,
                    label: 'Window size',
                    value: '${samples.length} samples',
                  ),
                  _Detail(
                    width: itemWidth,
                    label: 'Last sync',
                    value: formatRelativeTime(lastUpdated),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  int _columnsFor(double width) {
    if (width >= 980) return 4;
    if (width >= 660) return 3;
    if (width >= 420) return 2;
    return 1;
  }
}

class _Detail extends StatelessWidget {
  const _Detail({
    required this.width,
    required this.label,
    required this.value,
  });

  final double width;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return SizedBox(
      width: width,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Text(
      title,
      style: Theme.of(context).textTheme.titleMedium
          ?.copyWith(fontWeight: FontWeight.w600),
    );
  }
}
