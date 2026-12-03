import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/config/session_controller.dart';
import '../../../core/models/activity.dart';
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
    final alerts = ref.watch(
      liveControllerProvider(sessionId).select((state) => state.alerts),
    );

    return PageScaffold(
      title: 'Alerts',
      subtitle: 'Threshold crossings stay here until dismissed.',
      child: alerts.isEmpty
          ? EmptyState(
              icon: Icons.notifications_none_rounded,
              title: 'No threshold alerts',
              message: settings.isConfigured
                  ? 'CPU, memory, or disk threshold crossings will appear here.'
                  : 'Connect a daemon in Settings to monitor resource thresholds.',
              action: settings.isConfigured
                  ? null
                  : FilledButton.icon(
                      onPressed: () =>
                          ref
                              .read(selectedSectionProvider(sessionId).notifier)
                              .state = AppSection
                              .settings,
                      icon: const Icon(Icons.tune_rounded),
                      label: const Text('Open settings'),
                    ),
            )
          : ListView.separated(
              padding: const EdgeInsets.only(bottom: 24),
              itemCount: alerts.length,
              separatorBuilder: (context, index) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                final alert = alerts[alerts.length - index - 1];
                return _AlertTile(
                  alert: alert,
                  onDismiss: () => ref
                      .read(liveControllerProvider(sessionId).notifier)
                      .dismissAlert(alert.id),
                );
              },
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
