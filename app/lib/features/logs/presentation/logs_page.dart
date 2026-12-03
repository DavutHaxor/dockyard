import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/config/session_controller.dart';
import '../../../core/models/container.dart';
import '../../../core/models/container_log_line.dart';
import '../../../core/state/live_controller.dart';
import '../../../core/state/live_state.dart';
import '../../../core/state/logs_controller.dart';
import '../../../core/state/navigation.dart';
import '../../../core/utils/formatters.dart';
import '../../../shared/widgets/app_snack_bar.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/page_scaffold.dart';

class LogsPage extends ConsumerWidget {
  const LogsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sessionId = ref.watch(activeSessionIdProvider);
    final settings = ref.watch(activeSettingsProvider);

    if (!settings.isConfigured) {
      return PageScaffold(
        title: 'Logs',
        subtitle: 'Inspect container output from the daemon host.',
        child: EmptyState(
          icon: Icons.terminal_rounded,
          title: 'No daemon configured',
          message:
              'Add your server URL and admin token to read container logs '
              'from your homelab host.',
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
    final containers = live.containers;
    final selectedId = ref.watch(selectedLogContainerProvider(sessionId));
    final selected = _findContainer(containers, selectedId);

    return PageScaffold(
      title: 'Logs',
      subtitle: selected == null
          ? 'Inspect stdout and stderr from a container.'
          : '${selected.name} · ${selected.status}',
      actions: [
        IconButton.outlined(
          tooltip: 'Refresh containers',
          onPressed: () => _refresh(context, ref),
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
      child: containers.isEmpty
          ? EmptyState(
              icon: Icons.terminal_rounded,
              title: live.status == LiveStatus.error
                  ? 'No container data'
                  : 'No containers found',
              message: live.status == LiveStatus.error
                  ? live.message ??
                        'The Docker Engine on the daemon host is unreachable.'
                  : 'Create a container on the daemon host and it will appear '
                        'in this list.',
              action: OutlinedButton.icon(
                onPressed: () => _refresh(context, ref),
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Refresh'),
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _ContainerSelector(
                  containers: containers,
                  selectedId: selected?.id,
                  onChanged: (id) =>
                      ref
                              .read(
                                selectedLogContainerProvider(sessionId)
                                    .notifier,
                              )
                              .state =
                          id,
                ),
                const SizedBox(height: 16),
                Expanded(
                  child: selected == null
                      ? const EmptyState(
                          icon: Icons.terminal_rounded,
                          title: 'Choose a container',
                          message:
                              'Select a container above to load its latest log '
                              'lines and follow new output.',
                        )
                      : _LogViewer(
                          key: ValueKey('$sessionId:${selected.id}'),
                          sessionId: sessionId,
                          container: selected,
                        ),
                ),
              ],
            ),
    );
  }

  DockerContainer? _findContainer(
    List<DockerContainer> containers,
    String? id,
  ) {
    if (id == null) return null;
    for (final container in containers) {
      if (container.id == id) return container;
    }
    return null;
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
        message: 'Couldn’t refresh logs',
      );
    }
  }
}

class _ContainerSelector extends StatelessWidget {
  const _ContainerSelector({
    required this.containers,
    required this.selectedId,
    required this.onChanged,
  });

  final List<DockerContainer> containers;
  final String? selectedId;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final sorted = [...containers]
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

    return SizedBox(
      width: 360,
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: 'Container',
          prefixIcon: const Icon(Icons.inventory_2_outlined, size: 20),
          isDense: true,
          filled: true,
          fillColor: scheme.surfaceContainerLow,
        ),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<String>(
            isExpanded: true,
            value: selectedId,
            hint: const Text('Select a container'),
            items: [
              for (final container in sorted)
                DropdownMenuItem(
                  value: container.id,
                  child: Text(
                    container.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: onChanged,
          ),
        ),
      ),
    );
  }
}

class _LogViewer extends ConsumerStatefulWidget {
  const _LogViewer({
    super.key,
    required this.sessionId,
    required this.container,
  });

  final String sessionId;
  final DockerContainer container;

  @override
  ConsumerState<_LogViewer> createState() => _LogViewerState();
}

class _LogViewerState extends ConsumerState<_LogViewer> {
  final _scroll = ScrollController();
  bool _atBottom = true;
  bool _didInitialScroll = false;
  bool _jumpingToBottom = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_handleScroll);
  }

  @override
  void dispose() {
    _scroll
      ..removeListener(_handleScroll)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final follow = widget.container.isRunning;
    final request = (
      sessionId: widget.sessionId,
      containerId: widget.container.id,
      follow: follow,
    );
    final provider = logsControllerProvider(request);
    final logs = ref.watch(provider);

    ref.listen<LogsState>(provider, (previous, next) {
      final previousLength = previous?.lines.length ?? 0;
      if (previousLength == next.lines.length || next.lines.isEmpty) return;

      if (!_didInitialScroll) {
        _didInitialScroll = true;
        _jumpToBottom();
        return;
      }

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scroll.hasClients) return;
        final position = _scroll.position;
        final atBottom = position.pixels >= position.maxScrollExtent - 48;
        if (atBottom != _atBottom) {
          setState(() => _atBottom = atBottom);
        }
      });
    });

    if (!_didInitialScroll && logs.lines.isNotEmpty) {
      _didInitialScroll = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _jumpToBottom();
      });
    }

    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Container(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.6)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
            child: Row(
              children: [
                Icon(
                  Icons.terminal_rounded,
                  size: 19,
                  color: scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    widget.container.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Text(
                  '${logs.lines.length} '
                  '${logs.lines.length == 1 ? 'line' : 'lines'}',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 10),
                _LogStatusChip(status: logs.status, follow: logs.follow),
                const SizedBox(width: 4),
                IconButton(
                  tooltip: 'Reload logs',
                  visualDensity: VisualDensity.compact,
                  onPressed: ref.read(provider.notifier).retry,
                  icon: const Icon(Icons.refresh_rounded, size: 19),
                ),
                IconButton(
                  tooltip: 'Clear logs',
                  visualDensity: VisualDensity.compact,
                  onPressed: ref.read(provider.notifier).clear,
                  icon: const Icon(Icons.delete_sweep_outlined, size: 19),
                ),
              ],
            ),
          ),
          Divider(
            height: 1,
            color: scheme.outlineVariant.withValues(alpha: 0.6),
          ),
          if (logs.message != null && logs.lines.isNotEmpty)
            _LogNotice(
              message: logs.message!,
              onRetry: ref.read(provider.notifier).retry,
            ),
          Expanded(
            child: Stack(
              children: [
                Positioned.fill(
                  child: _LogBody(logs: logs, scroll: _scroll),
                ),
                if (!_atBottom && logs.lines.isNotEmpty)
                  Positioned(
                    right: 16,
                    bottom: 16,
                    child: FilledButton.tonalIcon(
                      onPressed: _jumpToBottom,
                      icon: const Icon(Icons.arrow_downward_rounded, size: 18),
                      label: const Text('Scroll down'),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _handleScroll() {
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    final atBottom = position.pixels >= position.maxScrollExtent - 48;
    if (_jumpingToBottom && !atBottom) return;
    if (atBottom != _atBottom) {
      setState(() => _atBottom = atBottom);
    }
  }

  void _jumpToBottom() {
    _jumpingToBottom = true;
    if (_atBottom != true) {
      setState(() => _atBottom = true);
    } else {
      _atBottom = true;
    }

    var attempts = 0;
    void jump() {
      if (!mounted) {
        _jumpingToBottom = false;
        return;
      }
      if (!_scroll.hasClients) {
        attempts++;
        if (attempts < 15) {
          WidgetsBinding.instance.addPostFrameCallback((_) => jump());
        } else {
          _jumpingToBottom = false;
        }
        return;
      }
      final position = _scroll.position;
      position.jumpTo(position.maxScrollExtent);
      attempts++;
      if (attempts < 15) {
        WidgetsBinding.instance.addPostFrameCallback((_) => jump());
      } else {
        _jumpingToBottom = false;
        final end = _scroll.position;
        final atBottom = end.pixels >= end.maxScrollExtent - 48;
        if (atBottom != _atBottom && mounted) {
          setState(() => _atBottom = atBottom);
        }
      }
    }

    WidgetsBinding.instance.addPostFrameCallback((_) => jump());
  }
}

class _LogBody extends StatelessWidget {
  const _LogBody({required this.logs, required this.scroll});

  final LogsState logs;
  final ScrollController scroll;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    if (logs.lines.isEmpty) {
      final (icon, message, showProgress) = switch (logs.status) {
        LogsStatus.error || LogsStatus.reconnecting => (
          Icons.cloud_off_rounded,
          logs.message ?? 'The log stream is unavailable.',
          false,
        ),
        LogsStatus.connecting || LogsStatus.idle => (
          Icons.hourglass_top_rounded,
          'Opening the log stream…',
          true,
        ),
        LogsStatus.ended => (
          Icons.check_circle_outline_rounded,
          'No log output was returned for this container.',
          false,
        ),
        LogsStatus.streaming => (
          Icons.more_horiz_rounded,
          'Waiting for output…',
          true,
        ),
      };

      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (showProgress)
                const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                Icon(icon, size: 28, color: scheme.onSurfaceVariant),
              const SizedBox(height: 12),
              Text(
                message,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return SelectionArea(
      child: Scrollbar(
        controller: scroll,
        thumbVisibility: true,
        child: ListView.builder(
          controller: scroll,
          padding: const EdgeInsets.fromLTRB(14, 10, 18, 18),
          itemCount: logs.lines.length,
          itemBuilder: (context, index) => _LogLineRow(line: logs.lines[index]),
        ),
      ),
    );
  }
}

class _LogLineRow extends StatelessWidget {
  const _LogLineRow({required this.line});

  final ContainerLogLine line;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final time = line.time;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Text.rich(
        TextSpan(
          children: [
            if (time != null)
              TextSpan(
                text: '${formatClock(time)}  ',
                style: TextStyle(color: scheme.onSurfaceVariant),
              ),
            TextSpan(
              text: line.message,
              style: TextStyle(
                color: line.isStderr ? scheme.error : scheme.onSurface,
              ),
            ),
          ],
        ),
        style: const TextStyle(
          fontFamily: 'monospace',
          fontSize: 12.5,
          height: 1.45,
        ),
      ),
    );
  }
}

class _LogStatusChip extends StatelessWidget {
  const _LogStatusChip({required this.status, required this.follow});

  final LogsStatus status;
  final bool follow;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final (label, color) = switch (status) {
      LogsStatus.streaming when follow => ('Live', _green(theme)),
      LogsStatus.streaming => ('Loaded', _green(theme)),
      LogsStatus.connecting ||
      LogsStatus.reconnecting => ('Connecting', _orange(theme)),
      LogsStatus.error => ('Offline', scheme.error),
      LogsStatus.ended => ('Snapshot', scheme.onSurfaceVariant),
      LogsStatus.idle => ('Idle', scheme.onSurfaceVariant),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: color,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Color _green(ThemeData theme) => theme.brightness == Brightness.dark
      ? Colors.green.shade300
      : Colors.green.shade700;

  Color _orange(ThemeData theme) => theme.brightness == Brightness.dark
      ? Colors.orange.shade300
      : Colors.orange.shade800;
}

class _LogNotice extends StatelessWidget {
  const _LogNotice({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Container(
      width: double.infinity,
      color: scheme.errorContainer,
      padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
      child: Row(
        children: [
          Icon(
            Icons.sync_problem_rounded,
            size: 17,
            color: scheme.onErrorContainer,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onErrorContainer,
              ),
            ),
          ),
          TextButton(
            onPressed: onRetry,
            style: TextButton.styleFrom(
              foregroundColor: scheme.onErrorContainer,
            ),
            child: const Text('Retry'),
          ),
        ],
      ),
    );
  }
}
