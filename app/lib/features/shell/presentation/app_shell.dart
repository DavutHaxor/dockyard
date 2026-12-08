import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/config/session_controller.dart';
import '../../../core/state/live_controller.dart';
import '../../../core/state/navigation.dart';
import '../../../shared/widgets/status_pill.dart';
import '../../alerts/presentation/alerts_page.dart';
import '../../containers/presentation/containers_page.dart';
import '../../events/presentation/events_page.dart';
import '../../logs/presentation/logs_page.dart';
import '../../metrics/presentation/metrics_page.dart';
import '../../overview/presentation/overview_page.dart';
import '../../processes/presentation/processes_page.dart';
import '../../settings/presentation/settings_page.dart';
import 'session_tabs.dart';

const _menuContentRadius = Radius.circular(16);

/// Desktop shell: session tabs across the top, then a permanent navigation rail
/// for the active session's sections.
class AppShell extends ConsumerWidget {
  const AppShell({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sessions = ref.watch(sessionControllerProvider);

    return CallbackShortcuts(
      bindings: _shortcutBindings(ref, sessions),
      child: Focus(
        autofocus: true,
        child: Scaffold(
          body: SafeArea(
            child: Column(
              children: [
                const SessionTabs(),
                Expanded(
                  child: _SessionShell(
                    key: ValueKey(sessions.activeId),
                    sessionId: sessions.activeId,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Map<ShortcutActivator, VoidCallback> _shortcutBindings(
    WidgetRef ref,
    SessionState state,
  ) {
    final controller = ref.read(sessionControllerProvider.notifier);
    final sessions = state.sessions;

    void selectAt(int index) {
      if (index < 0 || index >= sessions.length) return;
      controller.select(sessions[index].id);
    }

    void cycle(int direction) {
      if (sessions.length < 2) return;
      final current = sessions.indexWhere(
        (session) => session.id == state.activeId,
      );
      final next = (current + direction) % sessions.length;
      controller.select(sessions[next].id);
    }

    const digits = [
      LogicalKeyboardKey.digit1,
      LogicalKeyboardKey.digit2,
      LogicalKeyboardKey.digit3,
      LogicalKeyboardKey.digit4,
      LogicalKeyboardKey.digit5,
      LogicalKeyboardKey.digit6,
      LogicalKeyboardKey.digit7,
      LogicalKeyboardKey.digit8,
      LogicalKeyboardKey.digit9,
    ];
    const numpad = [
      LogicalKeyboardKey.numpad1,
      LogicalKeyboardKey.numpad2,
      LogicalKeyboardKey.numpad3,
      LogicalKeyboardKey.numpad4,
      LogicalKeyboardKey.numpad5,
      LogicalKeyboardKey.numpad6,
      LogicalKeyboardKey.numpad7,
      LogicalKeyboardKey.numpad8,
      LogicalKeyboardKey.numpad9,
    ];

    final bindings = <ShortcutActivator, VoidCallback>{
      const SingleActivator(LogicalKeyboardKey.tab, control: true): () =>
          cycle(1),
      const SingleActivator(
        LogicalKeyboardKey.tab,
        control: true,
        shift: true,
      ): () =>
          cycle(-1),
      const SingleActivator(LogicalKeyboardKey.digit0, control: true): () =>
          selectAt(9),
      const SingleActivator(LogicalKeyboardKey.numpad0, control: true): () =>
          selectAt(9),
    };

    for (var index = 0; index < digits.length; index++) {
      bindings[SingleActivator(digits[index], control: true)] = () =>
          selectAt(index);
      bindings[SingleActivator(numpad[index], control: true)] = () =>
          selectAt(index);
    }

    return bindings;
  }
}

class _SessionShell extends ConsumerStatefulWidget {
  const _SessionShell({super.key, required this.sessionId});

  final String sessionId;

  @override
  ConsumerState<_SessionShell> createState() => _SessionShellState();
}

class _SessionShellState extends ConsumerState<_SessionShell> {
  static const _pages = <Widget>[
    OverviewPage(),
    ContainersPage(),
    LogsPage(),
    ProcessesPage(),
    MetricsPage(),
    EventsPage(),
    AlertsPage(),
    SettingsPage(),
  ];

  final _destinationKeys = List<GlobalKey>.generate(8, (_) => GlobalKey());
  int? _hoveredIndex;

  void _updateHoveredDestination(Offset position) {
    final centers = <double>[];
    for (final key in _destinationKeys) {
      final renderObject = key.currentContext?.findRenderObject();
      if (renderObject is! RenderBox || !renderObject.hasSize) return;
      centers.add(
        renderObject.localToGlobal(renderObject.size.center(Offset.zero)).dy,
      );
    }

    for (var index = 0; index < centers.length; index++) {
      final lowerBound = index == 0
          ? centers[index] - (centers[index + 1] - centers[index]) / 2
          : (centers[index - 1] + centers[index]) / 2;
      final upperBound = index == centers.length - 1
          ? centers[index] + (centers[index] - centers[index - 1]) / 2
          : (centers[index] + centers[index + 1]) / 2;
      if (position.dy >= lowerBound && position.dy < upperBound) {
        if (_hoveredIndex != index) setState(() => _hoveredIndex = index);
        return;
      }
    }
    if (_hoveredIndex != null) setState(() => _hoveredIndex = null);
  }

  @override
  Widget build(BuildContext context) {
    final sessionId = widget.sessionId;
    final section = ref.watch(selectedSectionProvider(sessionId));
    final scheme = Theme.of(context).colorScheme;
    final hoverColor = scheme.primary.withValues(alpha: 0.08);
    final railTheme = Theme.of(context).copyWith(
      colorScheme: scheme.copyWith(
        primary: scheme.primary.withValues(alpha: 0),
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final extended = constraints.maxWidth >= 1080;
        final showLabels = constraints.maxHeight >= 760;
        return Row(
          children: [
            MouseRegion(
              onHover: (event) => _updateHoveredDestination(event.position),
              onExit: (_) {
                if (_hoveredIndex != null) {
                  setState(() => _hoveredIndex = null);
                }
              },
              child: Theme(
                data: railTheme,
                child: TooltipVisibility(
                  visible: false,
                  child: NavigationRail(
                    extended: extended,
                    minExtendedWidth: 232,
                    selectedIndex: section.index,
                    labelType: extended
                        ? NavigationRailLabelType.none
                        : showLabels
                        ? NavigationRailLabelType.all
                        : NavigationRailLabelType.none,
                    leading: Padding(
                      padding: EdgeInsets.fromLTRB(12, 4, 12, extended ? 4 : 6),
                      child: _Brand(extended: extended),
                    ),
                    leadingAtTop: true,
                    trailingAtBottom: true,
                    trailing: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
                      child: _RailStatus(
                        sessionId: sessionId,
                        extended: extended,
                      ),
                    ),
                    onDestinationSelected: (index) {
                      ref
                              .read(selectedSectionProvider(sessionId).notifier)
                              .state =
                          AppSection.values[index];
                    },
                    destinations: [
                      _navigationDestination(
                        'Overview',
                        Icons.space_dashboard_outlined,
                        Icons.space_dashboard_rounded,
                        hoverColor,
                        _destinationKeys[0],
                        hovered: _hoveredIndex == 0,
                      ),
                      _navigationDestination(
                        'Containers',
                        Icons.inventory_2_outlined,
                        Icons.inventory_2_rounded,
                        hoverColor,
                        _destinationKeys[1],
                        hovered: _hoveredIndex == 1,
                      ),
                      _navigationDestination(
                        'Logs',
                        Icons.terminal_outlined,
                        Icons.terminal_rounded,
                        hoverColor,
                        _destinationKeys[2],
                        hovered: _hoveredIndex == 2,
                      ),
                      _navigationDestination(
                        'Processes',
                        Icons.memory_outlined,
                        Icons.memory_rounded,
                        hoverColor,
                        _destinationKeys[3],
                        hovered: _hoveredIndex == 3,
                      ),
                      _navigationDestination(
                        'Metrics',
                        Icons.insights_outlined,
                        Icons.insights_rounded,
                        hoverColor,
                        _destinationKeys[4],
                        hovered: _hoveredIndex == 4,
                      ),
                      _navigationDestination(
                        'Events',
                        Icons.event_note_outlined,
                        Icons.event_note_rounded,
                        hoverColor,
                        _destinationKeys[5],
                        hovered: _hoveredIndex == 5,
                      ),
                      _navigationDestination(
                        'Alerts',
                        Icons.notifications_none_rounded,
                        Icons.notifications_active_rounded,
                        hoverColor,
                        _destinationKeys[6],
                        hovered: _hoveredIndex == 6,
                      ),
                      _navigationDestination(
                        'Settings',
                        Icons.tune_outlined,
                        Icons.tune_rounded,
                        hoverColor,
                        _destinationKeys[7],
                        hovered: _hoveredIndex == 7,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Expanded(
              child: ColoredBox(
                color: scheme.surfaceContainerLow,
                child: ClipRRect(
                  borderRadius: const BorderRadius.only(
                    topLeft: _menuContentRadius,
                    bottomLeft: _menuContentRadius,
                  ),
                  child: ColoredBox(
                    color: scheme.surface,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        for (var index = 0; index < _pages.length; index++)
                          Offstage(
                            offstage: section.index != index,
                            child: TickerMode(
                              enabled: section.index == index,
                              child: _pages[index],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

NavigationRailDestination _navigationDestination(
  String label,
  IconData icon,
  IconData selectedIcon,
  Color hoverColor,
  GlobalKey iconKey, {
  required bool hovered,
}) => NavigationRailDestination(
  icon: _InstantHoverIcon(
    key: iconKey,
    icon: icon,
    hoverColor: hoverColor,
    hovered: hovered,
  ),
  selectedIcon: _InstantHoverIcon(
    key: iconKey,
    icon: selectedIcon,
    hoverColor: hoverColor,
    hovered: hovered,
  ),
  label: Text(label),
);

class _InstantHoverIcon extends StatelessWidget {
  const _InstantHoverIcon({
    super.key,
    required this.icon,
    required this.hoverColor,
    required this.hovered,
  });

  final IconData icon;
  final Color hoverColor;
  final bool hovered;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 56,
    height: 32,
    child: DecoratedBox(
      key: ValueKey('navigation-highlight-${icon.codePoint}'),
      decoration: BoxDecoration(
        color: hovered ? hoverColor : Colors.transparent,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Center(child: Icon(icon)),
    ),
  );
}

class _Brand extends StatelessWidget {
  const _Brand({required this.extended});

  final bool extended;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final mark = Container(
      width: 42,
      height: 42,
      decoration: BoxDecoration(
        color: scheme.primary,
        borderRadius: BorderRadius.circular(13),
      ),
      child: Icon(Icons.sailing_rounded, color: scheme.onPrimary, size: 24),
    );

    if (!extended) {
      return Tooltip(message: 'Dockyard', child: mark);
    }

    return SizedBox(
      width: 200,
      child: Row(
        children: [
          mark,
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Dockyard',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                  ),
                ),
                Text(
                  'Homelab console',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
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

class _RailStatus extends ConsumerWidget {
  const _RailStatus({required this.sessionId, required this.extended});

  final String sessionId;
  final bool extended;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(
      liveControllerProvider(sessionId).select((state) => state.status),
    );

    return StatusPill(status: status, compact: !extended);
  }
}
