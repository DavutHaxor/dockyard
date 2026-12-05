import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

class PageScaffold extends StatelessWidget {
  const PageScaffold({
    super.key,
    required this.title,
    this.subtitle,
    this.actions = const [],
    this.fillBodyWidth = true,
    this.scrollBlankArea = true,
    required this.child,
  });

  final String title;
  final String? subtitle;
  final List<Widget> actions;
  final bool fillBodyWidth;
  final bool scrollBlankArea;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final horizontal = constraints.maxWidth < 760 ? 20.0 : 32.0;
          return _PageScrollHitArea(
            enabled: scrollBlankArea,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1280),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(horizontal, 24, horizontal, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.headlineSmall
                                      ?.copyWith(fontWeight: FontWeight.w600),
                                ),
                                if (subtitle != null)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: Text(
                                      subtitle!,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.bodyMedium
                                          ?.copyWith(
                                            color: theme
                                                .colorScheme
                                                .onSurfaceVariant,
                                          ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          if (actions.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(left: 16),
                              child: Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: actions,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      Expanded(
                        child: fillBodyWidth
                            ? SizedBox(width: double.infinity, child: child)
                            : child,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _PageScrollHitArea extends StatefulWidget {
  const _PageScrollHitArea({required this.enabled, required this.child});

  final bool enabled;
  final Widget child;

  @override
  State<_PageScrollHitArea> createState() => _PageScrollHitAreaState();
}

class _PageScrollHitAreaState extends State<_PageScrollHitArea> {
  ScrollableState? _scrollable;

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        _captureScrollable(notification.context);
        return false;
      },
      child: NotificationListener<ScrollMetricsNotification>(
        onNotification: (notification) {
          _captureScrollable(notification.context);
          return false;
        },
        child: Listener(
          behavior: HitTestBehavior.translucent,
          onPointerSignal: widget.enabled ? _handlePointerSignal : null,
          child: widget.child,
        ),
      ),
    );
  }

  void _captureScrollable(BuildContext? context) {
    if (context != null) _scrollable = Scrollable.maybeOf(context);
  }

  void _handlePointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || event.scrollDelta.dy == 0) return;
    final scrollable = _scrollable;
    if (scrollable == null || !scrollable.mounted) return;

    final renderObject = scrollable.context.findRenderObject();
    if (renderObject is RenderBox) {
      final rect = renderObject.localToGlobal(Offset.zero) & renderObject.size;
      if (rect.contains(event.position)) return;
    }

    scrollable.position.pointerScroll(event.scrollDelta.dy);
  }
}
