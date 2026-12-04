import 'package:material_ui/material_ui.dart';

/// Semantic flavor of an app snackbar.
enum AppSnackKind { success, info, error }

/// Builds the app's compact, theme-aware snackbars.
///
/// Color is used only as an accent (icon, border, and a subtle surface tint).
/// The message itself stays on `onSurface`, which keeps it readable in both
/// light and dark themes.
abstract final class AppSnackBar {
  static SnackBar build(
    ThemeData theme, {
    required String message,
    AppSnackKind kind = AppSnackKind.info,
    Duration? duration,
  }) {
    final scheme = theme.colorScheme;
    final accent = colorFor(theme, kind);
    final background = Color.alphaBlend(
      accent.withValues(alpha: 0.10),
      scheme.surfaceContainerHighest,
    );

    return SnackBar(
      content: Row(
        children: [
          Icon(iconFor(kind), size: 20, color: accent),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurface,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
      backgroundColor: background,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: accent.withValues(alpha: 0.35)),
      ),
      duration:
          duration ??
          (kind == AppSnackKind.error
              ? const Duration(seconds: 4)
              : const Duration(seconds: 2)),
    );
  }

  static void show(
    ScaffoldMessengerState messenger,
    ThemeData theme, {
    required String message,
    AppSnackKind kind = AppSnackKind.info,
    Duration? duration,
  }) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        build(theme, message: message, kind: kind, duration: duration),
      );
  }

  static Color colorFor(ThemeData theme, AppSnackKind kind) {
    final scheme = theme.colorScheme;
    return switch (kind) {
      AppSnackKind.success =>
        theme.brightness == Brightness.dark
            ? Colors.green.shade300
            : Colors.green.shade700,
      AppSnackKind.info => scheme.primary,
      AppSnackKind.error => scheme.error,
    };
  }

  static IconData iconFor(AppSnackKind kind) => switch (kind) {
    AppSnackKind.success => Icons.check_circle_rounded,
    AppSnackKind.info => Icons.info_rounded,
    AppSnackKind.error => Icons.error_rounded,
  };
}
