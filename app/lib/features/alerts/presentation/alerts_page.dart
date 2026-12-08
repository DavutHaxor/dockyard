import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/config/session_controller.dart';
import '../../../core/config/debug_options.dart';
import '../../../core/models/activity.dart';
import '../../../core/models/container.dart';
import '../../../core/state/live_controller.dart';
import '../../../core/state/navigation.dart';
import '../../../core/utils/formatters.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/page_scaffold.dart';

class AlertsPage extends ConsumerWidget {
  const AlertsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sessionId = ref.watch(activeSessionIdProvider);
    final settings = ref.watch(activeSettingsProvider);
    final configured = settings.isConfigured || ref.watch(fakeApiProvider);
    final provider = liveControllerProvider(sessionId);
    final containers = ref.watch(provider.select((state) => state.containers));
    final alerts = ref.watch(provider.select((state) => state.alerts));
    final stoppedContainers = containers
        .where((container) => container.isStopped)
        .toList(growable: false);

    return PageScaffold(
      title: 'Alerts',
      subtitle: 'Stopped containers and threshold alert history.',
      actions: alerts.isEmpty
          ? const []
          : [
              TextButton.icon(
                onPressed: () => ref.read(provider.notifier).clearAlerts(),
                icon: const Icon(Icons.delete_sweep_outlined),
                label: const Text('Clear all'),
              ),
            ],
      child: alerts.isEmpty && stoppedContainers.isEmpty
          ? EmptyState(
              icon: Icons.notifications_none_rounded,
              title: 'No alerts',
              message: configured
                  ? 'Stopped containers and CPU, memory, or disk threshold '
                        'crossings will appear here.'
                  : 'Connect a daemon in Settings to monitor resource thresholds.',
              action: configured
                  ? null
                  : FilledButton.icon(
                      onPressed: () => ref
                          .read(sessionControllerProvider.notifier)
                          .setTabSection(
                            ref.read(navigationTabIdProvider),
                            AppSection.settings,
                          ),
                      icon: const Icon(Icons.tune_rounded),
                      label: const Text('Open settings'),
                    ),
            )
          : ListView(
              padding: const EdgeInsets.only(bottom: 24),
              children: [
                if (stoppedContainers.isNotEmpty) ...[
                  const _AlertSectionTitle(title: 'Stopped containers'),
                  for (final container in stoppedContainers)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: _StoppedContainerTile(container: container),
                    ),
                ],
                if (alerts.isNotEmpty) ...[
                  if (stoppedContainers.isNotEmpty) const SizedBox(height: 16),
                  const _AlertSectionTitle(title: 'Threshold history'),
                  for (final alert in alerts.reversed)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: _AlertTile(
                        alert: alert,
                        onDismiss: () => ref
                            .read(liveControllerProvider(sessionId).notifier)
                            .dismissAlert(alert.id),
                      ),
                    ),
                ],
              ],
            ),
    );
  }
}

class _AlertSectionTitle extends StatelessWidget {
  const _AlertSectionTitle({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(title, style: Theme.of(context).textTheme.titleSmall),
  );
}

class _StoppedContainerTile extends StatelessWidget {
  const _StoppedContainerTile({required this.container});

  final DockerContainer container;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Card(
      margin: EdgeInsets.zero,
      child: ListTile(
        leading: Icon(Icons.stop_circle_outlined, color: scheme.tertiary),
        title: Text('Container stopped: ${container.name}'),
        subtitle: Text(container.status),
        trailing: Text(
          'Active',
          style: theme.textTheme.labelSmall?.copyWith(
            color: scheme.tertiary,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class _AlertTile extends StatelessWidget {
  const _AlertTile({required this.alert, required this.onDismiss});

  final ThresholdAlert alert;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final critical = alert.severity == AlertSeverity.critical;
    final color = critical ? scheme.error : Colors.orange;

    return Card(
      margin: EdgeInsets.zero,
      child: ListTile(
        leading: Icon(
          critical ? Icons.error_rounded : Icons.warning_amber_rounded,
          color: color,
        ),
        title: Text('${alert.metric} ${critical ? 'critical' : 'warning'}'),
        subtitle: Text(
          '${formatPercent(alert.value)} reached '
          '(threshold ${formatPercent(alert.threshold)})',
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              formatTimestamp(alert.timestamp),
              style: theme.textTheme.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(width: 8),
            IconButton(
              tooltip: 'Dismiss alert',
              onPressed: onDismiss,
              icon: const Icon(Icons.close_rounded),
            ),
          ],
        ),
      ),
    );
  }
}
