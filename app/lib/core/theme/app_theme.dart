import 'package:material_ui/material_ui.dart';

import 'theme_settings.dart';

abstract final class AppTheme {
  static ThemeData get light => build(
    brightness: Brightness.light,
    background: ThemePalette.defaultBackground.seed,
    accent: ThemePalette.defaultAccent.seed,
  );

  static ThemeData get dark => build(
    brightness: Brightness.dark,
    background: ThemePalette.defaultBackground.seed,
    accent: ThemePalette.defaultAccent.seed,
  );

  static ThemeData build({
    required Brightness brightness,
    required Color background,
    required Color accent,
  }) {
    final accentScheme = ColorScheme.fromSeed(
      seedColor: accent,
      brightness: brightness,
    );
    final backgroundScheme = ColorScheme.fromSeed(
      seedColor: background,
      brightness: brightness,
    );

    // Accent colors own interactive elements and charts; the background choice
    // owns neutral surfaces, outlines, and text. Mixing the two keeps the
    // accent vivid while letting the whole shell take on the chosen tint.
    final scheme = accentScheme.copyWith(
      surface: backgroundScheme.surface,
      onSurface: backgroundScheme.onSurface,
      onSurfaceVariant: backgroundScheme.onSurfaceVariant,
      surfaceDim: backgroundScheme.surfaceDim,
      surfaceBright: backgroundScheme.surfaceBright,
      surfaceContainerLowest: backgroundScheme.surfaceContainerLowest,
      surfaceContainerLow: backgroundScheme.surfaceContainerLow,
      surfaceContainer: backgroundScheme.surfaceContainer,
      surfaceContainerHigh: backgroundScheme.surfaceContainerHigh,
      surfaceContainerHighest: backgroundScheme.surfaceContainerHighest,
      outline: backgroundScheme.outline,
      outlineVariant: backgroundScheme.outlineVariant,
      inverseSurface: backgroundScheme.inverseSurface,
      onInverseSurface: backgroundScheme.onInverseSurface,
      surfaceTint: backgroundScheme.surfaceTint,
      shadow: backgroundScheme.shadow,
      scrim: backgroundScheme.scrim,
    );

    final inputBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide(color: scheme.outlineVariant),
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: scheme.surface,
      splashFactory: NoSplash.splashFactory,
      splashColor: Colors.transparent,
      highlightColor: Colors.transparent,
      hoverColor: Colors.transparent,
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant,
        thickness: 1,
        space: 1,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerHighest.withValues(alpha: 0.35),
        border: inputBorder,
        enabledBorder: inputBorder,
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: scheme.primary, width: 1.6),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: scheme.error),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: scheme.error, width: 1.6),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 14,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style:
            FilledButton.styleFrom(
              minimumSize: const Size(0, 44),
              padding: const EdgeInsets.symmetric(horizontal: 20),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ).copyWith(
              overlayColor: const WidgetStatePropertyAll(Colors.transparent),
            ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style:
            OutlinedButton.styleFrom(
              minimumSize: const Size(0, 44),
              padding: const EdgeInsets.symmetric(horizontal: 20),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ).copyWith(
              overlayColor: const WidgetStatePropertyAll(Colors.transparent),
            ),
      ),
      textButtonTheme: TextButtonThemeData(
        style:
            TextButton.styleFrom(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ).copyWith(
              overlayColor: const WidgetStatePropertyAll(Colors.transparent),
            ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(splashFactory: NoSplash.splashFactory)
            .copyWith(
              overlayColor: const WidgetStatePropertyAll(Colors.transparent),
            ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: scheme.surfaceContainerHighest.withValues(alpha: 0.4),
        selectedColor: scheme.primary.withValues(alpha: 0.16),
        secondarySelectedColor: scheme.primary.withValues(alpha: 0.16),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.65)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
        labelStyle: TextStyle(
          color: scheme.onSurfaceVariant,
          fontWeight: FontWeight.w500,
        ),
        secondaryLabelStyle: TextStyle(
          color: scheme.primary,
          fontWeight: FontWeight.w600,
        ),
        showCheckmark: false,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        indicatorColor: scheme.primary.withValues(alpha: 0.20),
        selectedIconTheme: IconThemeData(color: scheme.primary),
        unselectedIconTheme: IconThemeData(color: scheme.onSurfaceVariant),
        selectedLabelTextStyle: TextStyle(
          color: scheme.primary,
          fontWeight: FontWeight.w600,
        ),
        unselectedLabelTextStyle: TextStyle(color: scheme.onSurfaceVariant),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        width: 420,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      scrollbarTheme: ScrollbarThemeData(
        thumbColor: WidgetStatePropertyAll(
          scheme.onSurfaceVariant.withValues(alpha: 0.35),
        ),
        radius: const Radius.circular(8),
        thickness: const WidgetStatePropertyAll(6),
      ),
    );
  }
}
