import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/config/session_controller.dart';
import '../../../core/config/debug_options.dart';
import '../../../core/models/container.dart';
import '../../../core/models/container_log_line.dart';
import '../../../core/state/live_controller.dart';
import '../../../core/state/live_state.dart';
import '../../../core/state/logs_controller.dart';
import '../../../core/state/navigation.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/log_exporter.dart';
import '../../../shared/widgets/app_snack_bar.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/page_scaffold.dart';

enum _LogExportAction { text, json, clipboard }

const _exportSnackDuration = Duration(seconds: 2);

class LogsPage extends ConsumerStatefulWidget {
  const LogsPage({super.key});

  @override
  ConsumerState<LogsPage> createState() => _LogsPageState();
}

class _LogsPageState extends ConsumerState<LogsPage> {
  final _searchController = TextEditingController();
  final Map<String, String> _searchByContainer = {};
  String? _searchContainerId;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _syncSearchController(String? containerId) {
    if (_searchContainerId == containerId) return;
    _searchContainerId = containerId;
    final text = containerId == null
        ? ''
        : (_searchByContainer[containerId] ?? '');
    _searchController.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  @override
  Widget build(BuildContext context) {
    final sessionId = ref.watch(activeSessionIdProvider);
    final settings = ref.watch(activeSettingsProvider);
    final fakeApi = ref.watch(fakeApiProvider);

    if (!settings.isConfigured && !fakeApi) {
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
            onPressed: () => ref
                .read(sessionControllerProvider.notifier)
                .setTabSection(
                  ref.read(navigationTabIdProvider),
                  AppSection.settings,
                ),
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
    _syncSearchController(selected?.id);
    final searchQuery = selected == null
        ? ''
        : (_searchByContainer[selected.id] ?? '');

    return PageScaffold(
      title: 'Logs',
      subtitle: selected == null
          ? 'Inspect stdout and stderr from a container.'
          : '${selected.name} · ${selected.status}',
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
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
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
                      const SizedBox(width: 12),
                      Expanded(
                        child: _LogSearchField(
                          controller: _searchController,
                          enabled: selected != null,
                          onChanged: (value) {
                            final id = selected?.id;
                            if (id == null) return;
                            setState(() {
                              if (value.isEmpty) {
                                _searchByContainer.remove(id);
                              } else {
                                _searchByContainer[id] = value;
                              }
                            });
                          },
                          onClear: () {
                            final id = selected?.id;
                            if (id == null) return;
                            _searchController.clear();
                            setState(() => _searchByContainer.remove(id));
                          },
                        ),
                      ),
                    ],
                  ),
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
                          searchQuery: searchQuery,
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
          visualDensity: VisualDensity.compact,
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

class _LogSearchField extends StatelessWidget {
  const _LogSearchField({
    required this.controller,
    required this.enabled,
    required this.onChanged,
    required this.onClear,
  });

  final TextEditingController controller;
  final bool enabled;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, value, _) {
        final hasText = value.text.isNotEmpty;
        return TextField(
          controller: controller,
          enabled: enabled,
          expands: true,
          minLines: null,
          maxLines: null,
          onChanged: onChanged,
          decoration: InputDecoration(
            labelText: 'Search logs',
            hintText: 'Filter by text',
            prefixIcon: IconButton(
              tooltip: hasText ? 'Clear search' : 'Search logs',
              onPressed: hasText ? onClear : null,
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 0, minHeight: 0),
              padding: EdgeInsets.zero,
              icon: Icon(
                hasText ? Icons.close_rounded : Icons.search_rounded,
                size: 20,
              ),
            ),
            isDense: true,
            filled: true,
            fillColor: scheme.surfaceContainerLow,
          ),
        );
      },
    );
  }
}

class _LogViewer extends ConsumerStatefulWidget {
  const _LogViewer({
    super.key,
    required this.sessionId,
    required this.container,
    this.searchQuery = '',
  });

  final String sessionId;
  final DockerContainer container;
  final String searchQuery;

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
  void didUpdateWidget(covariant _LogViewer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.searchQuery != widget.searchQuery) {
      if (widget.searchQuery.isEmpty) {
        _jumpToBottom();
      } else {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !_scroll.hasClients) return;
          _scroll.jumpTo(0);
        });
      }
    }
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
    final query = widget.searchQuery.trim();
    final searching = query.isNotEmpty;
    final visibleLines = searching
        ? logs.lines
              .where(
                (line) =>
                    line.message.toLowerCase().contains(query.toLowerCase()),
              )
              .toList(growable: false)
        : logs.lines;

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
                  searching
                      ? '${visibleLines.length} '
                            '${visibleLines.length == 1 ? 'match' : 'matches'}'
                      : '${logs.lines.length} '
                            '${logs.lines.length == 1 ? 'line' : 'lines'}',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 10),
                _LogStatusChip(status: logs.status, follow: logs.follow),
                const SizedBox(width: 4),
                PopupMenuButton<_LogExportAction>(
                  tooltip: 'Export logs',
                  enabled: logs.lines.isNotEmpty,
                  icon: const Icon(Icons.save_alt_rounded, size: 19),
                  onSelected: (action) => _handleExport(action, logs.lines),
                  itemBuilder: (context) => const [
                    PopupMenuItem(
                      value: _LogExportAction.text,
                      child: Text('Export as .log'),
                    ),
                    PopupMenuItem(
                      value: _LogExportAction.json,
                      child: Text('Export as .json'),
                    ),
                    PopupMenuDivider(),
                    PopupMenuItem(
                      value: _LogExportAction.clipboard,
                      child: Text('Copy to clipboard'),
                    ),
                  ],
                ),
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
                  child: _LogBody(
                    logs: logs,
                    lines: visibleLines,
                    scroll: _scroll,
                    searchQuery: query,
                  ),
                ),
                if (!_atBottom && visibleLines.isNotEmpty)
                  Positioned(
                    right: 16,
                    bottom: 16,
                    child: FilledButton.icon(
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

  Future<void> _handleExport(
    _LogExportAction action,
    List<ContainerLogLine> lines,
  ) async {
    if (lines.isEmpty) return;

    final messenger = ScaffoldMessenger.of(context);
    final theme = Theme.of(context);
    final containerName = widget.container.name;
    final count =
        '${lines.length} '
        '${lines.length == 1 ? 'line' : 'lines'}';

    try {
      if (action == _LogExportAction.clipboard) {
        final text = LogExporter.encode(
          lines,
          LogExportFormat.text,
          containerName: containerName,
          includeHeader: false,
        );
        await Clipboard.setData(ClipboardData(text: text));
        if (!mounted) return;
        AppSnackBar.show(
          messenger,
          theme,
          kind: AppSnackKind.success,
          message: 'Copied $count to the clipboard',
          duration: _exportSnackDuration,
        );
        return;
      }

      final format = action == _LogExportAction.json
          ? LogExportFormat.json
          : LogExportFormat.text;
      final exportedAt = DateTime.now();
      final content = LogExporter.encode(
        lines,
        format,
        containerName: containerName,
        exportedAt: exportedAt,
      );
      final file = await LogExporter.save(
        content: content,
        containerName: containerName,
        format: format,
        exportedAt: exportedAt,
      );
      if (!mounted) return;
      AppSnackBar.show(
        messenger,
        theme,
        kind: AppSnackKind.success,
        message: 'Exported $count to ${file.path}',
        duration: _exportSnackDuration,
      );
    } catch (error) {
      if (!mounted) return;
      AppSnackBar.show(
        messenger,
        theme,
        kind: AppSnackKind.error,
        message: 'Couldn’t export logs: $error',
        duration: _exportSnackDuration,
      );
    }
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
  const _LogBody({
    required this.logs,
    required this.lines,
    required this.scroll,
    required this.searchQuery,
  });

  final LogsState logs;
  final List<ContainerLogLine> lines;
  final ScrollController scroll;
  final String searchQuery;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final searching = searchQuery.trim().isNotEmpty;

    if (lines.isEmpty) {
      if (searching && logs.lines.isNotEmpty) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.search_off_rounded,
                  size: 28,
                  color: scheme.onSurfaceVariant,
                ),
                const SizedBox(height: 12),
                Text(
                  'No matching log lines',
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
          itemCount: lines.length,
          itemBuilder: (context, index) =>
              _LogLineRow(line: lines[index], searchQuery: searchQuery),
        ),
      ),
    );
  }
}

class _LogLineRow extends StatelessWidget {
  const _LogLineRow({required this.line, required this.searchQuery});

  final ContainerLogLine line;
  final String searchQuery;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final time = line.time;
    final baseColor = line.isStderr ? scheme.error : scheme.onSurface;
    final highlightColor = theme.brightness == Brightness.dark
        ? Colors.amber.shade700.withValues(alpha: 0.45)
        : Colors.amber.shade200.withValues(alpha: 0.8);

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
            ..._highlightedSpans(
              line.message,
              searchQuery,
              baseColor: baseColor,
              highlightColor: highlightColor,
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

  List<InlineSpan> _highlightedSpans(
    String text,
    String query, {
    required Color baseColor,
    required Color highlightColor,
  }) {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      return [
        TextSpan(
          text: text,
          style: TextStyle(color: baseColor),
        ),
      ];
    }

    final lowerText = text.toLowerCase();
    final lowerQuery = trimmed.toLowerCase();
    final spans = <InlineSpan>[];
    var start = 0;

    while (true) {
      final index = lowerText.indexOf(lowerQuery, start);
      if (index < 0) {
        if (start < text.length) {
          spans.add(
            TextSpan(
              text: text.substring(start),
              style: TextStyle(color: baseColor),
            ),
          );
        }
        break;
      }
      if (index > start) {
        spans.add(
          TextSpan(
            text: text.substring(start, index),
            style: TextStyle(color: baseColor),
          ),
        );
      }
      spans.add(
        TextSpan(
          text: text.substring(index, index + trimmed.length),
          style: TextStyle(
            color: baseColor,
            backgroundColor: highlightColor,
            fontWeight: FontWeight.w600,
          ),
        ),
      );
      start = index + trimmed.length;
    }

    return spans.isEmpty
        ? [
            TextSpan(
              text: text,
              style: TextStyle(color: baseColor),
            ),
          ]
        : spans;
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
      LogsStatus.streaming when follow => ('Live', _accent(theme)),
      LogsStatus.streaming => ('Loaded', _accent(theme)),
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

  Color _accent(ThemeData theme) => theme.colorScheme.primary;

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
