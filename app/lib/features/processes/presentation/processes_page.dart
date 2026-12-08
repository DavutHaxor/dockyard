import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/config/session_controller.dart';
import '../../../core/config/debug_options.dart';
import '../../../core/config/settings.dart';
import '../../../core/models/host_process.dart';
import '../../../core/state/live_controller.dart';
import '../../../core/state/live_state.dart';
import '../../../core/state/navigation.dart';
import '../../../core/utils/formatters.dart';
import '../../../shared/widgets/app_snack_bar.dart';
import '../../../shared/widgets/connection_banner.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/page_scaffold.dart';

class ProcessesPage extends ConsumerStatefulWidget {
  const ProcessesPage({super.key});

  @override
  ConsumerState<ProcessesPage> createState() => _ProcessesPageState();
}

class _ProcessesPageState extends ConsumerState<ProcessesPage> {
  final _search = TextEditingController();
  ProcessSort _sort = ProcessSort.cpu;
  bool _ascending = false;
  bool _refreshing = false;

  @override
  void initState() {
    super.initState();
    final sessionId = ref.read(activeSessionIdProvider);
    final settings = ref.read(sessionSettingsProvider(sessionId));
    _sort = settings.processSort;
    _ascending = settings.processSortAscending;
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sessionId = ref.watch(activeSessionIdProvider);
    final settings = ref.watch(activeSettingsProvider);
    final fakeApi = ref.watch(fakeApiProvider);

    if (!settings.isConfigured && !fakeApi) {
      return PageScaffold(
        title: 'Processes',
        subtitle: 'Inspect host process CPU and memory usage.',
        child: EmptyState(
          icon: Icons.memory_rounded,
          title: 'No daemon configured',
          message:
              'Connect to your daemon to view processes running on the host.',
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
    final visibleProcesses = _filterAndSort(live.processes);
    final showBanner =
        live.status == LiveStatus.error ||
        live.status == LiveStatus.reconnecting;

    return PageScaffold(
      title: 'Processes',
      subtitle: _search.text.trim().isEmpty
          ? '${live.processes.length} processes'
          : '${visibleProcesses.length} of ${live.processes.length} processes',
      actions: [
        IconButton(
          tooltip: 'Refresh processes',
          onPressed: _refreshing ? null : () => _refresh(context, sessionId),
          icon: _refreshing
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.refresh_rounded),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (showBanner)
            ConnectionBanner(
              status: live.status,
              message: live.message,
              onRetry: ref
                  .read(liveControllerProvider(sessionId).notifier)
                  .retry,
            ),
          _ProcessControls(
            controller: _search,
            onSearchChanged: (_) => setState(() {}),
            onClearSearch: () {
              _search.clear();
              setState(() {});
            },
          ),
          const SizedBox(height: 14),
          Expanded(
            child: visibleProcesses.isEmpty
                ? _emptyProcesses(
                    sessionId: sessionId,
                    live: live,
                    searching: _search.text.trim().isNotEmpty,
                  )
                : _ProcessTable(
                    processes: visibleProcesses,
                    sort: _sort,
                    ascending: _ascending,
                    displayAccentColorOnSortedStats:
                        settings.displayAccentColorOnSortedStats,
                    onSortChanged: (sort) => _selectSort(sessionId, sort),
                  ),
          ),
        ],
      ),
    );
  }

  List<HostProcess> _filterAndSort(List<HostProcess> processes) {
    final query = _search.text.trim().toLowerCase();
    final result = processes.where((process) {
      if (query.isEmpty) return true;
      return process.pid.toString().contains(query) ||
          process.user.toLowerCase().contains(query) ||
          process.command.toLowerCase().contains(query);
    }).toList();

    result.sort((a, b) {
      final comparison = switch (_sort) {
        ProcessSort.cpu => a.cpuPercent.compareTo(b.cpuPercent),
        ProcessSort.memory => a.memoryBytes.compareTo(b.memoryBytes),
        ProcessSort.runtime => a.runtimeSeconds.compareTo(b.runtimeSeconds),
        ProcessSort.pid => a.pid.compareTo(b.pid),
        ProcessSort.user => a.user.toLowerCase().compareTo(
          b.user.toLowerCase(),
        ),
        ProcessSort.command => a.command.toLowerCase().compareTo(
          b.command.toLowerCase(),
        ),
      };
      final orderedComparison = _ascending ? comparison : -comparison;
      return orderedComparison != 0
          ? orderedComparison
          : a.pid.compareTo(b.pid);
    });

    return result;
  }

  void _selectSort(String sessionId, ProcessSort sort) {
    final ascending = _sort == sort ? !_ascending : false;
    setState(() {
      _sort = sort;
      _ascending = ascending;
    });
    unawaited(_saveSort(sessionId, sort, ascending));
  }

  Future<void> _saveSort(
    String sessionId,
    ProcessSort sort,
    bool ascending,
  ) async {
    final current = ref.read(sessionSettingsProvider(sessionId));
    if (current.processSort == sort &&
        current.processSortAscending == ascending) {
      return;
    }

    try {
      await ref
          .read(sessionControllerProvider.notifier)
          .saveSettings(
            sessionId,
            current.copyWith(
              processSort: sort,
              processSortAscending: ascending,
            ),
          );
    } catch (_) {
      if (!mounted) return;
      AppSnackBar.show(
        ScaffoldMessenger.of(context),
        Theme.of(context),
        kind: AppSnackKind.error,
        message: 'Couldn’t save process sort settings',
      );
    }
  }

  Widget _emptyProcesses({
    required String sessionId,
    required LiveState live,
    required bool searching,
  }) {
    if (searching) {
      return EmptyState(
        icon: Icons.search_off_rounded,
        title: 'No matching processes',
        message: 'Try a different PID, user, or command.',
        action: TextButton(
          onPressed: () {
            _search.clear();
            setState(() {});
          },
          child: const Text('Clear search'),
        ),
      );
    }

    if (live.status == LiveStatus.error ||
        live.status == LiveStatus.reconnecting) {
      return EmptyState(
        icon: Icons.memory_rounded,
        title: 'Waiting for process data',
        message:
            live.message ??
            'The daemon will send a process list when it reconnects.',
        action: OutlinedButton.icon(
          onPressed: ref.read(liveControllerProvider(sessionId).notifier).retry,
          icon: const Icon(Icons.sync_rounded),
          label: const Text('Reconnect'),
        ),
      );
    }

    if (live.status == LiveStatus.connecting) {
      return const Center(
        child: SizedBox(
          width: 28,
          height: 28,
          child: CircularProgressIndicator(strokeWidth: 2.5),
        ),
      );
    }

    return const EmptyState(
      icon: Icons.memory_rounded,
      title: 'Waiting for process data',
      message: 'The daemon has not sent a process snapshot yet.',
    );
  }

  Future<void> _refresh(BuildContext context, String sessionId) async {
    final messenger = ScaffoldMessenger.of(context);
    final theme = Theme.of(context);
    setState(() => _refreshing = true);
    try {
      await ref.read(liveControllerProvider(sessionId).notifier).refresh();
    } catch (_) {
      if (!mounted) return;
      AppSnackBar.show(
        messenger,
        theme,
        kind: AppSnackKind.error,
        message: 'Couldn’t refresh processes',
      );
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }
}

class _ProcessControls extends StatelessWidget {
  const _ProcessControls({
    required this.controller,
    required this.onSearchChanged,
    required this.onClearSearch,
  });

  final TextEditingController controller;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onClearSearch;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return TextField(
      controller: controller,
      onChanged: onSearchChanged,
      decoration: InputDecoration(
        hintText: 'Search PID, user, or command',
        prefixIcon: const Icon(Icons.search_rounded),
        suffixIcon: controller.text.isEmpty
            ? null
            : IconButton(
                tooltip: 'Clear search',
                onPressed: onClearSearch,
                icon: const Icon(Icons.close_rounded),
              ),
        isDense: true,
        filled: true,
        fillColor: scheme.surfaceContainerLow,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }
}

class _ProcessTable extends StatelessWidget {
  const _ProcessTable({
    required this.processes,
    required this.sort,
    required this.ascending,
    required this.displayAccentColorOnSortedStats,
    required this.onSortChanged,
  });

  final List<HostProcess> processes;
  final ProcessSort sort;
  final bool ascending;
  final bool displayAccentColorOnSortedStats;
  final ValueChanged<ProcessSort> onSortChanged;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth < 720 ? 720.0 : constraints.maxWidth;
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: width,
            child: Card(
              margin: EdgeInsets.zero,
              elevation: 0,
              clipBehavior: Clip.antiAlias,
              color: Theme.of(context).colorScheme.surfaceContainerLow,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                children: [
                  _ProcessHeader(
                    sort: sort,
                    ascending: ascending,
                    displayAccentColorOnSortedStats:
                        displayAccentColorOnSortedStats,
                    onSortChanged: onSortChanged,
                  ),
                  const Divider(height: 1),
                  Expanded(
                    child: ListView.separated(
                      itemCount: processes.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (context, index) => _ProcessRow(
                        process: processes[index],
                        sort: sort,
                        displayAccentColorOnSortedStats:
                            displayAccentColorOnSortedStats,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ProcessHeader extends StatelessWidget {
  const _ProcessHeader({
    required this.sort,
    required this.ascending,
    required this.displayAccentColorOnSortedStats,
    required this.onSortChanged,
  });

  final ProcessSort sort;
  final bool ascending;
  final bool displayAccentColorOnSortedStats;
  final ValueChanged<ProcessSort> onSortChanged;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.labelMedium?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      fontWeight: FontWeight.w600,
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Row(
        children: [
          _SortableHeaderCell(
            label: 'PID',
            value: ProcessSort.pid,
            width: 64,
            style: style,
            sort: sort,
            ascending: ascending,
            displayAccentColorOnSortedStats: displayAccentColorOnSortedStats,
            onSortChanged: onSortChanged,
          ),
          _SortableHeaderCell(
            label: 'USER',
            value: ProcessSort.user,
            width: 112,
            style: style,
            sort: sort,
            ascending: ascending,
            displayAccentColorOnSortedStats: displayAccentColorOnSortedStats,
            onSortChanged: onSortChanged,
          ),
          Expanded(
            child: _SortableHeaderCell(
              label: 'COMMAND',
              value: ProcessSort.command,
              style: style,
              sort: sort,
              ascending: ascending,
              displayAccentColorOnSortedStats: displayAccentColorOnSortedStats,
              onSortChanged: onSortChanged,
            ),
          ),
          _SortableHeaderCell(
            label: 'RUNTIME',
            value: ProcessSort.runtime,
            width: 90,
            style: style,
            alignEnd: true,
            sort: sort,
            ascending: ascending,
            displayAccentColorOnSortedStats: displayAccentColorOnSortedStats,
            onSortChanged: onSortChanged,
          ),
          _SortableHeaderCell(
            label: 'CPU',
            value: ProcessSort.cpu,
            width: 76,
            style: style,
            alignEnd: true,
            sort: sort,
            ascending: ascending,
            displayAccentColorOnSortedStats: displayAccentColorOnSortedStats,
            onSortChanged: onSortChanged,
          ),
          _SortableHeaderCell(
            label: 'MEMORY',
            value: ProcessSort.memory,
            width: 132,
            style: style,
            alignEnd: true,
            sort: sort,
            ascending: ascending,
            displayAccentColorOnSortedStats: displayAccentColorOnSortedStats,
            onSortChanged: onSortChanged,
          ),
        ],
      ),
    );
  }
}

class _SortableHeaderCell extends StatelessWidget {
  const _SortableHeaderCell({
    required this.label,
    required this.value,
    this.width,
    required this.style,
    required this.sort,
    required this.ascending,
    required this.displayAccentColorOnSortedStats,
    required this.onSortChanged,
    this.alignEnd = false,
  });

  final String label;
  final ProcessSort value;
  final double? width;
  final TextStyle? style;
  final ProcessSort sort;
  final bool ascending;
  final bool displayAccentColorOnSortedStats;
  final ValueChanged<ProcessSort> onSortChanged;
  final bool alignEnd;

  @override
  Widget build(BuildContext context) {
    final selected = sort == value;
    final scheme = Theme.of(context).colorScheme;

    return SizedBox(
      width: width,
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: () => onSortChanged(value),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          child: Row(
            mainAxisAlignment: alignEnd
                ? MainAxisAlignment.end
                : MainAxisAlignment.start,
            children: [
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: selected && displayAccentColorOnSortedStats
                      ? style?.copyWith(color: scheme.primary)
                      : style,
                ),
              ),
              if (selected) ...[
                const SizedBox(width: 4),
                Icon(
                  ascending
                      ? Icons.arrow_upward_rounded
                      : Icons.arrow_downward_rounded,
                  size: 15,
                  color: displayAccentColorOnSortedStats
                      ? scheme.primary
                      : scheme.onSurfaceVariant,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ProcessRow extends StatelessWidget {
  const _ProcessRow({
    required this.process,
    required this.sort,
    required this.displayAccentColorOnSortedStats,
  });

  final HostProcess process;
  final ProcessSort sort;
  final bool displayAccentColorOnSortedStats;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    bool highlighted(ProcessSort column) =>
        displayAccentColorOnSortedStats && sort == column;
    TextStyle? sortedStyle(TextStyle? style, ProcessSort column) =>
        highlighted(column)
        ? style?.copyWith(color: scheme.primary, fontWeight: FontWeight.w600)
        : style;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          _ValueCell(
            '${process.pid}',
            width: 64,
            style: sortedStyle(theme.textTheme.labelLarge, ProcessSort.pid),
          ),
          _ValueCell(
            process.user,
            width: 112,
            style: sortedStyle(theme.textTheme.bodySmall, ProcessSort.user),
            muted: !highlighted(ProcessSort.user),
          ),
          Expanded(
            child: Text(
              process.command.isEmpty ? '—' : process.command,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: sortedStyle(
                theme.textTheme.bodyMedium,
                ProcessSort.command,
              ),
            ),
          ),
          _ValueCell(
            formatUptime(process.runtimeSeconds),
            width: 90,
            style: sortedStyle(theme.textTheme.bodySmall, ProcessSort.runtime),
            alignEnd: true,
          ),
          _ValueCell(
            formatPercent(process.cpuPercent),
            width: 76,
            style: sortedStyle(theme.textTheme.bodySmall, ProcessSort.cpu),
            alignEnd: true,
          ),
          SizedBox(
            width: 132,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  formatBytes(process.memoryBytes),
                  style: sortedStyle(
                    theme.textTheme.bodySmall,
                    ProcessSort.memory,
                  ),
                ),
                Text(
                  formatPercent(process.memoryPercent),
                  style: highlighted(ProcessSort.memory)
                      ? theme.textTheme.labelSmall?.copyWith(
                          color: scheme.primary,
                          fontWeight: FontWeight.w600,
                        )
                      : theme.textTheme.labelSmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ValueCell extends StatelessWidget {
  const _ValueCell(
    this.value, {
    required this.width,
    required this.style,
    this.alignEnd = false,
    this.muted = false,
  });

  final String value;
  final double width;
  final TextStyle? style;
  final bool alignEnd;
  final bool muted;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    child: Text(
      value,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: alignEnd ? TextAlign.end : TextAlign.start,
      style: muted
          ? style?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            )
          : style,
    ),
  );
}
