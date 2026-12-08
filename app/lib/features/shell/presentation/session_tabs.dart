import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/config/session.dart';
import '../../../core/config/session_controller.dart';
import '../../../core/config/settings.dart';
import '../../../core/config/visibility_controller.dart';
import '../../../core/state/live_controller.dart';
import '../../../core/state/live_state.dart';
import '../../../core/state/navigation.dart';
import '../../../shared/widgets/app_snack_bar.dart';
import '../../../shared/widgets/status_pill.dart';

/// Browser-style main-session tabs and temporary views backed by those sessions.
class SessionTabs extends ConsumerStatefulWidget {
  const SessionTabs({super.key});

  @override
  ConsumerState<SessionTabs> createState() => _SessionTabsState();
}

class _SessionTabsState extends ConsumerState<SessionTabs> {
  final _scroll = ScrollController();
  final _surfaceKey = GlobalKey();
  final _tabKeys = <String, GlobalKey>{};
  String? _lastActiveId;
  bool _showScrollbar = false;
  int? _pressedPointer;
  String? _pressedTabId;
  int? _dragOldIndex;
  Offset? _pointerDownPosition;
  Offset? _pointerOffset;
  Offset? _dragPosition;
  List<SessionTab>? _dragPreviewTabs;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Rect? _tabRect(SessionTab tab) {
    final renderObject = _keyFor(tab.id).currentContext?.findRenderObject();
    if (renderObject is! RenderBox || !renderObject.hasSize) return null;
    return renderObject.localToGlobal(Offset.zero) & renderObject.size;
  }

  void _handlePointerDown(PointerDownEvent event, List<SessionTab> tabs) {
    if (event.kind != PointerDeviceKind.mouse ||
        event.buttons != kPrimaryMouseButton ||
        _pressedPointer != null) {
      return;
    }

    for (var index = 0; index < tabs.length; index++) {
      final tab = tabs[index];
      final rect = _tabRect(tab);
      if (rect == null || !rect.contains(event.position)) continue;
      setState(() {
        _pressedPointer = event.pointer;
        _pressedTabId = tab.id;
        _dragOldIndex = index;
        _pointerDownPosition = event.position;
        _pointerOffset = event.position - rect.topLeft;
      });
      return;
    }
  }

  void _handlePointerMove(PointerMoveEvent event, List<SessionTab> tabs) {
    if (event.pointer != _pressedPointer ||
        (event.buttons & kPrimaryMouseButton) == 0) {
      return;
    }

    final tabId = _pressedTabId;
    final pointerDownPosition = _pointerDownPosition;
    if (tabId == null || pointerDownPosition == null) return;
    if (_dragPreviewTabs == null &&
        (event.position - pointerDownPosition).distance < 6) {
      return;
    }

    final previewTabs = _dragPreviewTabs ?? [...tabs];
    final targetIndex = _targetIndexFor(previewTabs, tabId, event.position.dx);
    final sourceIndex = previewTabs.indexWhere((tab) => tab.id == tabId);
    if (sourceIndex < 0) return;
    final reorderedTabs = [...previewTabs];
    if (sourceIndex != targetIndex) {
      final draggedTab = reorderedTabs.removeAt(sourceIndex);
      reorderedTabs.insert(targetIndex, draggedTab);
    }

    setState(() {
      _dragPreviewTabs = reorderedTabs;
      _dragPosition = event.position;
    });
  }

  int _targetIndexFor(List<SessionTab> tabs, String draggedId, double x) {
    var index = 0;
    for (final tab in tabs) {
      if (tab.id == draggedId) continue;
      final rect = _tabRect(tab);
      if (rect != null && x > rect.center.dx) index++;
    }
    return index.clamp(0, tabs.length - 1);
  }

  void _handlePointerUp(PointerEvent event) {
    if (event.pointer != _pressedPointer) return;
    final draggedId = _pressedTabId;
    final oldIndex = _dragOldIndex;
    final previewTabs = _dragPreviewTabs;
    final newIndex = previewTabs?.indexWhere((tab) => tab.id == draggedId);
    setState(_resetDragState);

    if (draggedId != null &&
        oldIndex != null &&
        newIndex != null &&
        newIndex >= 0 &&
        oldIndex != newIndex) {
      unawaited(
        ref
            .read(sessionControllerProvider.notifier)
            .reorderTabs(oldIndex, newIndex),
      );
    }
  }

  void _handlePointerCancel(PointerCancelEvent event) {
    if (event.pointer == _pressedPointer) setState(_resetDragState);
  }

  void _resetDragState() {
    _pressedPointer = null;
    _pressedTabId = null;
    _dragOldIndex = null;
    _pointerDownPosition = null;
    _pointerOffset = null;
    _dragPosition = null;
    _dragPreviewTabs = null;
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(sessionControllerProvider);
    final scheme = Theme.of(context).colorScheme;
    final navigationRailWidth = MediaQuery.sizeOf(context).width >= 1080
        ? 232.0
        : 80.0;
    final tabWidth = navigationRailWidth - 2 * 8.0;

    if (_lastActiveId != state.activeTabId) {
      _lastActiveId = state.activeTabId;
      _ensureVisible(state.activeTabId);
    }

    final visibleTabs = _dragPreviewTabs ?? state.tabs;
    final draggedTab = _pressedTabId == null
        ? null
        : state.tabById(_pressedTabId!);
    final draggedSession = draggedTab == null
        ? null
        : state.sessionById(draggedTab.sessionId);
    final surfaceRenderObject = _surfaceKey.currentContext?.findRenderObject();
    final dragPosition =
        _dragPosition != null &&
            surfaceRenderObject is RenderBox &&
            surfaceRenderObject.hasSize
        ? surfaceRenderObject.globalToLocal(_dragPosition!)
        : null;

    return Container(
      height: 54,
      color: scheme.surfaceContainerLow,
      child: Stack(
        key: _surfaceKey,
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: Row(
              children: [
                Expanded(
                  child: NotificationListener<ScrollMetricsNotification>(
                    onNotification: (notification) {
                      final overflowing =
                          notification.metrics.maxScrollExtent > 0.5;
                      if (overflowing != _showScrollbar) {
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (mounted && overflowing != _showScrollbar) {
                            setState(() => _showScrollbar = overflowing);
                          }
                        });
                      }
                      return false;
                    },
                    child: Scrollbar(
                      controller: _scroll,
                      thumbVisibility: _showScrollbar,
                      trackVisibility: _showScrollbar,
                      thickness: 4,
                      child: Listener(
                        onPointerSignal: _handlePointerSignal,
                        onPointerDown: (event) =>
                            _handlePointerDown(event, state.tabs),
                        onPointerMove: (event) =>
                            _handlePointerMove(event, state.tabs),
                        onPointerUp: _handlePointerUp,
                        onPointerCancel: _handlePointerCancel,
                        child: SingleChildScrollView(
                          controller: _scroll,
                          physics: const NeverScrollableScrollPhysics(),
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.fromLTRB(8, 7, 8, 7),
                          child: Row(
                            children: [
                              for (final tab in visibleTabs)
                                if (state.sessionById(tab.sessionId)
                                    case final session?)
                                  Padding(
                                    key: _keyFor(tab.id),
                                    padding: const EdgeInsets.only(right: 4),
                                    child: MouseRegion(
                                      cursor: _dragPosition == null
                                          ? SystemMouseCursors.grab
                                          : SystemMouseCursors.grabbing,
                                      child: Opacity(
                                        opacity:
                                            tab.id == _pressedTabId &&
                                                _dragPosition != null
                                            ? 0.28
                                            : 1,
                                        child: _SessionTab(
                                          tab: tab,
                                          session: session,
                                          width: tabWidth,
                                          active: tab.id == state.activeTabId,
                                          canClose: tab.isMain
                                              ? state.sessions.length > 1
                                              : true,
                                          onSelect: () => unawaited(
                                            ref
                                                .read(
                                                  sessionControllerProvider
                                                      .notifier,
                                                )
                                                .selectTab(tab.id),
                                          ),
                                          onClose: () => unawaited(
                                            _closeTab(tab, session),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                              Padding(
                                padding: const EdgeInsets.only(right: 4),
                                child: _AddSessionButton(
                                  onPressed: () => _addSession(context),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (draggedTab != null &&
              draggedSession != null &&
              dragPosition != null)
            Positioned(
              left: dragPosition.dx - (_pointerOffset?.dx ?? 0),
              top: 7,
              child: IgnorePointer(
                child: Opacity(
                  key: ValueKey('drag-preview-${draggedTab.id}'),
                  opacity: 0.82,
                  child: Transform.scale(
                    scale: 1.035,
                    child: Material(
                      color: Colors.transparent,
                      elevation: 10,
                      shadowColor: scheme.shadow.withValues(alpha: 0.4),
                      borderRadius: BorderRadius.circular(10),
                      child: _SessionTab(
                        tab: draggedTab,
                        session: draggedSession,
                        width: tabWidth,
                        active: true,
                        canClose: draggedTab.isMain
                            ? state.sessions.length > 1
                            : true,
                        onSelect: () {},
                        onClose: () {},
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  GlobalKey _keyFor(String tabId) => _tabKeys.putIfAbsent(
    tabId,
    () => GlobalKey(debugLabel: 'session-tab-$tabId'),
  );

  void _ensureVisible(String tabId) {
    final key = _keyFor(tabId);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final context = key.currentContext;
      if (context == null) return;
      Scrollable.ensureVisible(
        context,
        alignment: 0.5,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
      );
    });
  }

  void _handlePointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (event) {
      if (!_scroll.hasClients) return;
      final scrollEvent = event as PointerScrollEvent;
      final delta = scrollEvent.scrollDelta.dy != 0
          ? scrollEvent.scrollDelta.dy
          : scrollEvent.scrollDelta.dx;
      if (delta == 0) return;

      final position = _scroll.position;
      final target = (position.pixels + delta).clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      );
      if (target != position.pixels) _scroll.jumpTo(target);
    });
  }

  Future<void> _closeTab(SessionTab tab, DockyardSession session) async {
    if (!tab.isMain) {
      await ref.read(sessionControllerProvider.notifier).removeTab(tab.id);
      return;
    }

    final hasSavedConnection =
        session.settings.adminToken.trim().isNotEmpty ||
        session.settings.normalizedServerUrl.isNotEmpty;
    if (hasSavedConnection) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Close session?'),
          content: const Text(
            'This session has a saved server address or admin token. '
            'Closing it removes the session and its saved connection settings.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Close session'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }

    await ref.read(sessionControllerProvider.notifier).remove(session.id);
  }

  Future<void> _addSession(BuildContext context) async {
    final draft = await showDialog<_NewSessionDraft>(
      context: context,
      builder: (context) => const _AddSessionDialog(),
    );
    if (draft == null || !mounted) return;

    await ref
        .read(sessionControllerProvider.notifier)
        .add(settings: draft.settings, name: draft.name);
    if (!context.mounted) return;
    AppSnackBar.show(
      ScaffoldMessenger.of(context),
      Theme.of(context),
      kind: AppSnackKind.success,
      message: 'Session added',
    );
  }
}

class _SessionTab extends ConsumerWidget {
  const _SessionTab({
    required this.tab,
    required this.session,
    required this.width,
    required this.active,
    required this.canClose,
    required this.onSelect,
    required this.onClose,
  });

  final SessionTab tab;
  final DockyardSession session;
  final double width;
  final bool active;
  final bool canClose;
  final VoidCallback onSelect;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final status = ref.watch(
      liveControllerProvider(session.id).select((state) => state.status),
    );
    final color = active ? scheme.primary : scheme.onSurfaceVariant;

    final title = tab.isMain
        ? session.displayName
        : '${session.displayName}/${tab.selectedSection.label}';
    return Listener(
      onPointerDown: (event) {
        if (event.buttons == kMiddleMouseButton && canClose) onClose();
      },
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onSelect,
          mouseCursor: SystemMouseCursors.click,
          borderRadius: BorderRadius.circular(10),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            width: width,
            height: 40,
            padding: const EdgeInsets.fromLTRB(12, 0, 6, 0),
            decoration: BoxDecoration(
              color: active
                  ? Color.alphaBlend(
                      scheme.primary.withValues(alpha: 0.10),
                      scheme.surface,
                    )
                  : scheme.surfaceContainerLow.withValues(alpha: 0.3),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: active
                    ? scheme.primary.withValues(alpha: 0.45)
                    : Colors.transparent,
              ),
            ),
            child: Row(
              children: [
                _SessionStatusDot(status: status),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: color,
                      fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                    ),
                  ),
                ),
                if (canClose)
                  Semantics(
                    label: tab.isMain ? 'Close session' : 'Close tab',
                    button: true,
                    child: InkResponse(
                      onTap: onClose,
                      mouseCursor: SystemMouseCursors.click,
                      radius: 14,
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Icon(
                          Icons.close_rounded,
                          size: 16,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  )
                else
                  const SizedBox(width: 4),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AddSessionButton extends StatelessWidget {
  const _AddSessionButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsets.only(right: 4),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onPressed,
          mouseCursor: SystemMouseCursors.click,
          borderRadius: BorderRadius.circular(10),
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: scheme.surfaceContainerLow.withValues(alpha: 0.3),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: scheme.outlineVariant.withValues(alpha: 0.45),
              ),
            ),
            child: Icon(
              Icons.add_rounded,
              size: 20,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}

class _SessionStatusDot extends StatelessWidget {
  const _SessionStatusDot({required this.status});

  final LiveStatus status;

  @override
  Widget build(BuildContext context) {
    final color = StatusPill.colorFor(context, status);
    return Semantics(
      label: StatusPill.labelFor(status),
      child: Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
    );
  }
}

class _NewSessionDraft {
  const _NewSessionDraft({required this.name, required this.settings});

  final String name;
  final DockyardSettings settings;
}

class _AddSessionDialog extends ConsumerStatefulWidget {
  const _AddSessionDialog();

  @override
  ConsumerState<_AddSessionDialog> createState() => _AddSessionDialogState();
}

class _AddSessionDialogState extends ConsumerState<_AddSessionDialog> {
  final _formKey = GlobalKey<FormState>();
  final _serverController = TextEditingController();
  final _tokenController = TextEditingController();
  final _nameController = TextEditingController();

  @override
  void dispose() {
    _serverController.dispose();
    _tokenController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final visibility = ref.watch(fieldVisibilityProvider);
    return AlertDialog(
      title: const Text('Add session'),
      content: SizedBox(
        width: 440,
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _serverController,
                autofocus: true,
                keyboardType: TextInputType.url,
                textInputAction: TextInputAction.next,
                autocorrect: false,
                validator: DockyardSettings.validateServerUrl,
                decoration: const InputDecoration(
                  labelText: 'Server URL',
                  hintText: 'https://dockyard.example.com',
                  helperText:
                      'Leave the URL and token blank to create an empty '
                      'session you can configure later.',
                  helperMaxLines: 2,
                  prefixIcon: Icon(Icons.link_rounded),
                ),
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _tokenController,
                obscureText: !visibility.showAdminToken,
                autocorrect: false,
                enableSuggestions: false,
                textInputAction: TextInputAction.next,
                validator: DockyardSettings.validateAdminToken,
                decoration: InputDecoration(
                  labelText: 'Admin token',
                  hintText: 'DOCKYARD_ADMIN_TOKEN',
                  prefixIcon: const Icon(Icons.key_rounded),
                  suffixIcon: IconButton(
                    tooltip: visibility.showAdminToken
                        ? 'Hide token'
                        : 'Show token',
                    onPressed: () => unawaited(
                      ref
                          .read(fieldVisibilityProvider.notifier)
                          .setShowAdminToken(!visibility.showAdminToken),
                    ),
                    icon: Icon(
                      visibility.showAdminToken
                          ? Icons.visibility_off_rounded
                          : Icons.visibility_rounded,
                      size: 20,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _nameController,
                textInputAction: TextInputAction.done,
                onFieldSubmitted: (_) => _submit(),
                decoration: const InputDecoration(
                  labelText: 'Session name (optional)',
                  hintText: 'Home lab',
                  helperText: 'Defaults to the daemon host name.',
                  prefixIcon: Icon(Icons.label_outline_rounded),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton.icon(
          onPressed: _submit,
          icon: const Icon(Icons.add_rounded, size: 18),
          label: const Text('Add session'),
        ),
      ],
    );
  }

  void _submit() {
    final serverUrl = _serverController.text.trim();
    final adminToken = _tokenController.text.trim();
    final isEmptySession = serverUrl.isEmpty && adminToken.isEmpty;

    // A blank form creates a session with no daemon yet. As soon as either
    // field is filled, both must be valid so tabs don't end up half-configured.
    if (!isEmptySession && !(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    Navigator.of(context).pop(
      _NewSessionDraft(
        name: _nameController.text.trim(),
        settings: DockyardSettings(
          serverUrl: serverUrl,
          adminToken: adminToken,
        ).normalized(),
      ),
    );
  }
}
