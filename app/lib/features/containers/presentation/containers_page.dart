import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/config/session_controller.dart';
import '../../../core/models/container.dart';
import '../../../core/state/live_controller.dart';
import '../../../core/state/live_state.dart';
import '../../../core/state/logs_controller.dart';
import '../../../core/state/navigation.dart';
import '../../../shared/widgets/app_snack_bar.dart';
import '../../../shared/widgets/connection_banner.dart';
import '../../../shared/widgets/container_tile.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/page_scaffold.dart';

enum _ContainerFilter { all, running, stopped }

enum _ContainerSort {
  name('Name'),
  state('State'),
  image('Image'),
  created('Newest');

  const _ContainerSort(this.label);

  final String label;
}

class ContainersPage extends ConsumerStatefulWidget {
  const ContainersPage({super.key});

  @override
  ConsumerState<ContainersPage> createState() => _ContainersPageState();
}

class _ContainersPageState extends ConsumerState<ContainersPage> {
  final _search = TextEditingController();
  _ContainerFilter _filter = _ContainerFilter.all;
  _ContainerSort _sort = _ContainerSort.name;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sessionId = ref.watch(activeSessionIdProvider);
    final settings = ref.watch(activeSettingsProvider);

    if (!settings.isConfigured) {
      return PageScaffold(
        title: 'Containers',
        subtitle: 'Start, stop, and restart workloads on the daemon host.',
        child: EmptyState(
          icon: Icons.inventory_2_outlined,
          title: 'No daemon configured',
          message:
              'Add your server URL and admin token to see the containers '
              'running on your homelab host.',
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
    final filtered = _applyFilter(live.containers);
    final showBanner =
        live.status == LiveStatus.error ||
        live.status == LiveStatus.reconnecting;

    return PageScaffold(
      title: 'Containers',
      subtitle:
          '${live.runningContainers} running · '
          '${live.containers.length} total',
      actions: [
        IconButton.outlined(
          tooltip: 'Refresh',
          onPressed: () => _refresh(context),
          icon: const Icon(Icons.refresh_rounded),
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
          if (live.containers.isNotEmpty) ...[
            _SummaryChips(containers: live.containers),
            const SizedBox(height: 14),
          ],
          _Filters(
            searchController: _search,
            filter: _filter,
            sort: _sort,
            visibleCount: filtered.length,
            totalCount: live.containers.length,
            onSearchChanged: (_) => setState(() {}),
            onFilterChanged: (filter) => setState(() => _filter = filter),
            onSortChanged: (sort) => setState(() => _sort = sort),
          ),
          const SizedBox(height: 16),
          Expanded(
            child: filtered.isEmpty
                ? _EmptyList(
                    hasContainers: live.containers.isEmpty,
                    searching: _search.text.trim().isNotEmpty,
                    filter: _filter,
                    status: live.status,
                    message: live.message,
                    onRefresh: () => _refresh(context),
                    onClear: () {
                      _search.clear();
                      setState(() => _filter = _ContainerFilter.all);
                    },
                  )
                : ListView.separated(
                    padding: const EdgeInsets.only(bottom: 28),
                    itemCount: filtered.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final container = filtered[index];
                      return ContainerTile(
                        container: container,
                        stats: live.statsFor(container.id),
                        busy: live.pendingActions.contains(container.id),
                        onStart: () =>
                            _performAction(container, ContainerAction.start),
                        onStop: () => _confirmAndPerform(
                          context,
                          container,
                          ContainerAction.stop,
                        ),
                        onRestart: () => _confirmAndPerform(
                          context,
                          container,
                          ContainerAction.restart,
                        ),
                        onLogs: () {
                          ref
                                  .read(
                                    selectedLogContainerProvider(sessionId)
                                        .notifier,
                                  )
                                  .state =
                              container.id;
                          ref
                              .read(selectedSectionProvider(sessionId).notifier)
                              .state = AppSection
                              .logs;
                        },
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  List<DockerContainer> _applyFilter(List<DockerContainer> containers) {
    final query = _search.text.trim().toLowerCase();
    final filtered = containers.where((container) {
      final matchesFilter = switch (_filter) {
        _ContainerFilter.all => true,
        _ContainerFilter.running => container.isRunning,
        _ContainerFilter.stopped => !container.isRunning,
      };
      if (!matchesFilter) return false;
      if (query.isEmpty) return true;
      return container.name.toLowerCase().contains(query) ||
          container.image.toLowerCase().contains(query) ||
          container.state.toLowerCase().contains(query) ||
          container.id.toLowerCase().startsWith(query) ||
          container.matchesPort(query);
    }).toList();

    filtered.sort((a, b) {
      final result = switch (_sort) {
        _ContainerSort.name => _compareNames(a, b),
        _ContainerSort.state => _stateRank(a).compareTo(_stateRank(b)),
        _ContainerSort.image => a.image.toLowerCase().compareTo(
          b.image.toLowerCase(),
        ),
        _ContainerSort.created => b.created.compareTo(a.created),
      };
      return result != 0 ? result : _compareNames(a, b);
    });

    return List.unmodifiable(filtered);
  }

  int _compareNames(DockerContainer a, DockerContainer b) =>
      a.name.toLowerCase().compareTo(b.name.toLowerCase());

  int _stateRank(DockerContainer container) {
    if (container.isRunning) return 0;
    if (container.isPaused) return 1;
    return 2;
  }

  Future<void> _confirmAndPerform(
    BuildContext context,
    DockerContainer container,
    ContainerAction action,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('${action.label} container?'),
        content: Text(
          action == ContainerAction.stop
              ? '“${container.name}” will stop running. You can start it again later.'
              : '“${container.name}” will restart. Active connections may be interrupted.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(action.label),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _performAction(container, action);
  }

  Future<void> _refresh(BuildContext context) async {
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
        message: 'Couldn’t refresh containers',
      );
    }
  }

  Future<void> _performAction(
    DockerContainer container,
    ContainerAction action,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final theme = Theme.of(context);
    final sessionId = ref.read(activeSessionIdProvider);
    try {
      await ref
          .read(liveControllerProvider(sessionId).notifier)
          .performAction(container.id, action);
      AppSnackBar.show(
        messenger,
        theme,
        kind: AppSnackKind.success,
        message: '${action.label} requested for ${container.name}',
      );
    } catch (_) {
      AppSnackBar.show(
        messenger,
        theme,
        kind: AppSnackKind.error,
        message: 'Couldn’t ${action.label.toLowerCase()} ${container.name}',
      );
    }
  }
}

class _SummaryChips extends StatelessWidget {
  const _SummaryChips({required this.containers});

  final List<DockerContainer> containers;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final running = containers.where((container) => container.isRunning).length;
    final paused = containers.where((container) => container.isPaused).length;
    final stopped = containers.where((container) => container.isStopped).length;
    final runningColor = theme.brightness == Brightness.dark
        ? Colors.green.shade300
        : Colors.green.shade700;
    final pausedColor = theme.brightness == Brightness.dark
        ? Colors.orange.shade300
        : Colors.orange.shade800;

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        _SummaryChip(label: 'Running', count: running, color: runningColor),
        _SummaryChip(label: 'Paused', count: paused, color: pausedColor),
        _SummaryChip(
          label: 'Stopped',
          count: stopped,
          color: scheme.onSurfaceVariant,
        ),
        _SummaryChip(
          label: 'Total',
          count: containers.length,
          color: scheme.primary,
        ),
      ],
    );
  }
}

class _SummaryChip extends StatelessWidget {
  const _SummaryChip({
    required this.label,
    required this.count,
    required this.color,
  });

  final String label;
  final int count;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.24)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 7),
          Text(
            '$count',
            style: theme.textTheme.labelLarge?.copyWith(
              color: color,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _Filters extends StatelessWidget {
  const _Filters({
    required this.searchController,
    required this.filter,
    required this.sort,
    required this.visibleCount,
    required this.totalCount,
    required this.onSearchChanged,
    required this.onFilterChanged,
    required this.onSortChanged,
  });

  final TextEditingController searchController;
  final _ContainerFilter filter;
  final _ContainerSort sort;
  final int visibleCount;
  final int totalCount;
  final ValueChanged<String> onSearchChanged;
  final ValueChanged<_ContainerFilter> onFilterChanged;
  final ValueChanged<_ContainerSort> onSortChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    final search = TextField(
      controller: searchController,
      onChanged: onSearchChanged,
      decoration: InputDecoration(
        hintText: 'Search by name, image, state, or port',
        prefixIcon: const Icon(Icons.search_rounded, size: 20),
        suffixIcon: searchController.text.isEmpty
            ? null
            : IconButton(
                tooltip: 'Clear search',
                onPressed: () {
                  searchController.clear();
                  onSearchChanged('');
                },
                icon: const Icon(Icons.close_rounded, size: 18),
              ),
        isDense: true,
      ),
    );

    final chips = Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final option in _ContainerFilter.values)
          ChoiceChip(
            label: Text(switch (option) {
              _ContainerFilter.all => 'All',
              _ContainerFilter.running => 'Running',
              _ContainerFilter.stopped => 'Stopped',
            }),
            selected: filter == option,
            onSelected: (_) => onFilterChanged(option),
            showCheckmark: false,
            visualDensity: VisualDensity.compact,
          ),
        PopupMenuButton<_ContainerSort>(
          tooltip: 'Sort containers',
          initialValue: sort,
          onSelected: onSortChanged,
          itemBuilder: (context) => [
            for (final option in _ContainerSort.values)
              PopupMenuItem(value: option, child: Text(option.label)),
          ],
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.sort_rounded,
                  size: 18,
                  color: scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 6),
                Text(
                  'Sort: ${sort.label}',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(left: 4),
          child: Text(
            '$visibleCount of $totalCount',
            style: theme.textTheme.labelMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 760) {
          return Row(
            children: [
              SizedBox(width: 340, child: search),
              const SizedBox(width: 16),
              Expanded(child: chips),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [search, const SizedBox(height: 10), chips],
        );
      },
    );
  }
}

class _EmptyList extends StatelessWidget {
  const _EmptyList({
    required this.hasContainers,
    required this.searching,
    required this.filter,
    required this.status,
    required this.message,
    required this.onRefresh,
    required this.onClear,
  });

  final bool hasContainers;
  final bool searching;
  final _ContainerFilter filter;
  final LiveStatus status;
  final String? message;
  final VoidCallback onRefresh;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    if (!hasContainers) {
      return EmptyState(
        icon: Icons.inventory_2_outlined,
        title: status == LiveStatus.error
            ? 'No container data'
            : 'No containers found',
        message: status == LiveStatus.error
            ? message ?? 'The Docker Engine on the daemon host is unreachable.'
            : 'Dockyard did not receive any containers from the daemon. '
                  'Create one with Docker Compose and it will appear here.',
        action: OutlinedButton.icon(
          onPressed: onRefresh,
          icon: const Icon(Icons.refresh_rounded),
          label: const Text('Refresh'),
        ),
      );
    }

    return EmptyState(
      icon: Icons.search_off_rounded,
      title: 'No matching containers',
      message: _filteredOutMessage,
      action: TextButton.icon(
        onPressed: onClear,
        icon: const Icon(Icons.filter_alt_off_rounded),
        label: const Text('Clear filters'),
      ),
    );
  }

  String get _filteredOutMessage {
    if (searching && filter != _ContainerFilter.all) {
      return 'No containers match your search and filter.';
    }
    if (searching) return 'No containers match your search.';
    return 'There are no containers in this state right now.';
  }
}
