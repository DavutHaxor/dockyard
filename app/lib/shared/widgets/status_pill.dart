import 'package:material_ui/material_ui.dart';

import '../../core/state/live_state.dart';

class StatusPill extends StatelessWidget {
  const StatusPill({super.key, required this.status, this.compact = false});

  final LiveStatus status;
  final bool compact;

  static String labelFor(LiveStatus status) => switch (status) {
    LiveStatus.disabled => 'Setup needed',
    LiveStatus.connecting => 'Connecting',
    LiveStatus.live => 'Live',
    LiveStatus.reconnecting => 'Reconnecting',
    LiveStatus.error => 'Offline',
  };

  static Color colorFor(BuildContext context, LiveStatus status) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return switch (status) {
      LiveStatus.disabled => scheme.onSurfaceVariant,
      LiveStatus.connecting || LiveStatus.reconnecting =>
        theme.brightness == Brightness.dark
            ? Colors.orange.shade300
            : Colors.orange.shade800,
      LiveStatus.live => scheme.primary,
      LiveStatus.error => scheme.error,
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = colorFor(context, status);
    final label = labelFor(status);

    final pill = Container(
      padding: compact
          ? const EdgeInsets.symmetric(horizontal: 5, vertical: 6)
          : const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style:
                (compact
                        ? theme.textTheme.labelSmall
                        : theme.textTheme.labelMedium)
                    ?.copyWith(color: color, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );

    return compact
        ? Tooltip(
            message: label,
            child: FittedBox(fit: BoxFit.scaleDown, child: pill),
          )
        : pill;
  }
}
