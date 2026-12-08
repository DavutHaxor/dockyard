import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/config/session_controller.dart';
import '../../../core/config/debug_options.dart';
import '../../../core/models/activity.dart';
import '../../../core/state/live_controller.dart';
import '../../../core/state/navigation.dart';
import '../../../core/utils/formatters.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/page_scaffold.dart';

class EventsPage extends ConsumerWidget {
  const EventsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sessionId = ref.watch(activeSessionIdProvider);
    final settings = ref.watch(activeSettingsProvider);
    final configured = settings.isConfigured || ref.watch(fakeApiProvider);
    final events = ref.watch(
      liveControllerProvider(sessionId).select((state) => state.events),
    );

    return PageScaffold(
      title: 'Events',
      subtitle: 'Container lifecycle, threshold, and daemon connection events.',
      actions: events.isEmpty
          ? const []
          : [
              TextButton.icon(
                onPressed: () => _confirmClearAll(context, ref, sessionId),
                icon: const Icon(Icons.delete_sweep_outlined),
                label: const Text('Clear all'),
              ),
            ],
      child: events.isEmpty
          ? EmptyState(
              icon: Icons.event_note_outlined,
              title: 'No events yet',
              message: configured
                  ? 'Container starts, stops, exits, threshold crossings, and '
                        'daemon disconnects will appear here.'
                  : 'Connect a daemon in Settings to start collecting events.',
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
          : ListView.separated(
              padding: const EdgeInsets.only(bottom: 24),
              itemCount: events.length,
              separatorBuilder: (context, index) => const SizedBox(height: 8),
              itemBuilder: (context, index) =>
                  _EventTile(event: events[events.length - index - 1]),
            ),
    );
  }

  Future<void> _confirmClearAll(
    BuildContext context,
    WidgetRef ref,
    String sessionId,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear all events?'),
        content: const Text(
          'This removes all events currently shown for this session. '
          'New events will continue to appear.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Clear all'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    ref.read(liveControllerProvider(sessionId).notifier).clearEvents();
  }
}

class _EventTile extends StatelessWidget {
  const _EventTile({required this.event});

  final ActivityEvent event;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final (icon, color, title) = switch (event.kind) {
      ActivityEventKind.containerStarted => (
        Icons.play_circle_outline_rounded,
        scheme.primary,
        'Container started',
      ),
      ActivityEventKind.containerStopped => (
        Icons.stop_circle_outlined,
        scheme.tertiary,
        'Container stopped',
      ),
      ActivityEventKind.containerDied => (
        Icons.error_outline_rounded,
        scheme.error,
        'Container exited',
      ),
      ActivityEventKind.daemonDisconnected => (
        Icons.cloud_off_outlined,
        scheme.error,
        'Daemon disconnected',
      ),
      ActivityEventKind.thresholdWarning => (
        Icons.warning_amber_rounded,
        Colors.orange,
        'Threshold warning',
      ),
      ActivityEventKind.thresholdCritical => (
        Icons.error_rounded,
        scheme.error,
        'Critical threshold',
      ),
    };

    return Card(
      margin: EdgeInsets.zero,
      child: ListTile(
        leading: Icon(icon, color: color),
        title: Text(title),
        subtitle: Text(event.detail),
        trailing: Text(
          formatTimestamp(event.timestamp),
          textAlign: TextAlign.end,
          style: theme.textTheme.labelSmall?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}
