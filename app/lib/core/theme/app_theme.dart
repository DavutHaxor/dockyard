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
    double backgroundIntensity = AppThemeState.defaultBackgroundIntensity,
    double accentIntensity = AppThemeState.defaultAccentIntensity,
  }) {
    final accentIsNeutral = HSLColor.fromColor(accent).saturation < 0.08;
    final accentScheme = ColorScheme.fromSeed(
      seedColor: accent,
      brightness: brightness,
      dynamicSchemeVariant: accentIsNeutral
          ? DynamicSchemeVariant.monochrome
          : DynamicSchemeVariant.tonalSpot,
    );

    // Material's default tonal palette mutes the seed considerably. Blend the
    // generated roles toward a vivid seed-derived color so choosing red really
    // produces red charts, buttons, and tabs instead of a dusty brown.
    final accentMix = accentIntensity.clamp(0.0, 1.0);
    final Color primary;
    final Color secondary;
    final Color tertiary;
    if (accentIsNeutral) {
      final vivid = accent;
      primary = Color.lerp(accentScheme.secondary, vivid, accentMix)!;
      secondary = Color.lerp(accentScheme.tertiary, vivid, accentMix)!;
      tertiary = Color.lerp(accentScheme.outline, vivid, accentMix)!;
    } else {
      primary = Color.lerp(
        accentScheme.primary,
        _vivid(accent, brightness),
        accentMix,
      )!;
      secondary = Color.lerp(
        accentScheme.secondary,
        _vivid(
          accent,
          brightness,
          hueShift: 24,
          toneShift: 0.05,
          saturationShift: -0.1,
        ),
        accentMix,
      )!;
      tertiary = Color.lerp(
        accentScheme.tertiary,
        _vivid(
          accent,
          brightness,
          hueShift: -28,
          toneShift: -0.05,
          saturationShift: -0.16,
        ),
        accentMix,
      )!;
    }

    final surfaces = _BackgroundSurfaces.build(
      seed: background,
      brightness: brightness,
      intensity: backgroundIntensity,
    );

    final onPrimary = accentIsNeutral
        ? accent == ThemePalette.white.seed
              ? Colors.black
              : accentMix >= 0.5
              ? Colors.white
              : _onColor(primary)
        : _isRedPurple(accent)
        ? accentMix == 0
              ? Colors.black
              : Colors.white
        : _onColor(primary);

    final scheme = accentScheme.copyWith(
      primary: primary,
      onPrimary: onPrimary,
      secondary: secondary,
      onSecondary: _onColor(secondary),
      tertiary: tertiary,
      onTertiary: _onColor(tertiary),
      surface: surfaces.surface,
      onSurface: surfaces.onSurface,
      onSurfaceVariant: surfaces.onSurface,
      surfaceDim: surfaces.surfaceDim,
      surfaceBright: surfaces.surfaceBright,
      surfaceContainerLowest: surfaces.containerLowest,
      surfaceContainerLow: surfaces.containerLow,
      surfaceContainer: surfaces.container,
      surfaceContainerHigh: surfaces.containerHigh,
      surfaceContainerHighest: surfaces.containerHighest,
      outline: surfaces.outline,
      outlineVariant: surfaces.outlineVariant,
      inverseSurface: surfaces.inverseSurface,
      onInverseSurface: surfaces.onInverseSurface,
      surfaceTint: primary,
    );

    final inputBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide(color: scheme.outlineVariant),
    );
    final tooltipBackground = Color.alphaBlend(
      scheme.primary.withValues(alpha: 0.82),
      scheme.surfaceContainerHigh,
    );
    final buttonMouseCursor = WidgetStateProperty.resolveWith<MouseCursor?>(
      (states) => states.contains(WidgetState.disabled)
          ? SystemMouseCursors.basic
          : SystemMouseCursors.click,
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
      iconTheme: IconThemeData(color: scheme.onSurface),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: tooltipBackground,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: scheme.outlineVariant.withValues(alpha: 0.8),
          ),
        ),
        textStyle: TextStyle(
          color: _onColor(tooltipBackground),
          fontSize: 12,
          fontWeight: FontWeight.w500,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerHighest.withValues(alpha: 0.35),
        hintStyle: TextStyle(color: surfaces.onSurfaceVariant),
        helperStyle: TextStyle(color: surfaces.onSurfaceVariant),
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
              mouseCursor: buttonMouseCursor,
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
              mouseCursor: buttonMouseCursor,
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
              mouseCursor: buttonMouseCursor,
            ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(splashFactory: NoSplash.splashFactory)
            .copyWith(
              overlayColor: const WidgetStatePropertyAll(Colors.transparent),
              mouseCursor: buttonMouseCursor,
            ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: scheme.surfaceContainerHighest.withValues(alpha: 0.4),
        selectedColor: scheme.primary.withValues(alpha: 0.22),
        secondarySelectedColor: scheme.primary.withValues(alpha: 0.22),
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
      sliderTheme: SliderThemeData(
        activeTrackColor: scheme.primary,
        thumbColor: scheme.primary,
        inactiveTrackColor: scheme.primary.withValues(alpha: 0.18),
        overlayColor: scheme.primary.withValues(alpha: 0.12),
        trackHeight: 4,
        thumbShape: const _LineSliderThumbShape(),
        overlayShape: SliderComponentShape.noOverlay,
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

  /// Builds a vivid version of [seed] that stays legible in the given
  /// [brightness]. Neutral seeds (black/gray) become tonal grays instead of
  /// picking up an artificial hue.
  static Color _vivid(
    Color seed,
    Brightness brightness, {
    double hueShift = 0,
    double toneShift = 0,
    double saturationShift = 0,
  }) {
    final hsl = HSLColor.fromColor(seed);
    if (hsl.saturation < 0.08) {
      final base = brightness == Brightness.light ? 0.16 : 0.82;
      final lightness = (base + toneShift).clamp(0.0, 1.0);
      return HSLColor.fromAHSL(1, 0, 0, lightness).toColor();
    }

    final baseLightness = brightness == Brightness.light ? 0.46 : 0.66;
    final lightness = (baseLightness + toneShift).clamp(0.12, 0.92);
    final saturation = (hsl.saturation + saturationShift).clamp(0.45, 1.0);
    final hue = (hsl.hue + hueShift) % 360;
    return HSLColor.fromAHSL(1, hue, saturation, lightness).toColor();
  }

  static Color _onColor(Color color) =>
      ThemeData.estimateBrightnessForColor(color) == Brightness.dark
      ? Colors.white
      : Colors.black;

  static bool _isRedPurple(Color color) {
    final hue = HSLColor.fromColor(color).hue;
    return hue >= 270 || hue <= 10;
  }
}

/// Surfaces derived from the chosen background seed. At intensity `0` the
/// result matches Material's soft tonal surface; at `1` the surface itself is
/// the chosen color. Text and outlines are recomputed from the final surface
/// so dark choices such as black stay readable.
class _BackgroundSurfaces {
  const _BackgroundSurfaces({
    required this.surface,
    required this.onSurface,
    required this.onSurfaceVariant,
    required this.surfaceDim,
    required this.surfaceBright,
    required this.containerLowest,
    required this.containerLow,
    required this.container,
    required this.containerHigh,
    required this.containerHighest,
    required this.outline,
    required this.outlineVariant,
    required this.inverseSurface,
    required this.onInverseSurface,
  });

  final Color surface;
  final Color onSurface;
  final Color onSurfaceVariant;
  final Color surfaceDim;
  final Color surfaceBright;
  final Color containerLowest;
  final Color containerLow;
  final Color container;
  final Color containerHigh;
  final Color containerHighest;
  final Color outline;
  final Color outlineVariant;
  final Color inverseSurface;
  final Color onInverseSurface;

  factory _BackgroundSurfaces.build({
    required Color seed,
    required Brightness brightness,
    required double intensity,
  }) {
    final neutral = HSLColor.fromColor(seed).saturation < 0.08;
    final scheme = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: brightness,
      dynamicSchemeVariant: neutral
          ? DynamicSchemeVariant.monochrome
          : DynamicSchemeVariant.tonalSpot,
    );
    final mix = intensity.clamp(0.0, 1.0);
    final surface = Color.lerp(scheme.surface, seed, mix)!;
    final isLight =
        ThemeData.estimateBrightnessForColor(surface) == Brightness.light;

    Color lighten(Color base, double amount) =>
        Color.lerp(base, Colors.white, amount)!;
    Color darken(Color base, double amount) =>
        Color.lerp(base, Colors.black, amount)!;

    final containerLowest = isLight
        ? lighten(surface, 0.28)
        : darken(surface, 0.18);
    final containerLow = isLight
        ? lighten(surface, 0.14)
        : lighten(surface, 0.05);
    final container = isLight ? surface : lighten(surface, 0.09);
    final containerHigh = isLight
        ? darken(surface, 0.05)
        : lighten(surface, 0.14);
    final containerHighest = isLight
        ? darken(surface, 0.10)
        : lighten(surface, 0.20);
    final surfaceDim = isLight ? darken(surface, 0.08) : darken(surface, 0.12);
    final surfaceBright = isLight
        ? lighten(surface, 0.08)
        : lighten(surface, 0.14);

    final onSurface = isLight
        ? const Color(0xFF16181D)
        : const Color(0xFFF4F5F7);
    final onSurfaceVariant = Color.lerp(onSurface, surface, 0.38)!;
    final outline = Color.lerp(onSurface, surface, 0.58)!;
    final outlineVariant = Color.lerp(onSurface, surface, 0.78)!;
    final inverseSurface = isLight
        ? const Color(0xFF16181D)
        : const Color(0xFFF4F5F7);
    final onInverseSurface = isLight
        ? const Color(0xFFF4F5F7)
        : const Color(0xFF16181D);

    return _BackgroundSurfaces(
      surface: surface,
      onSurface: onSurface,
      onSurfaceVariant: onSurfaceVariant,
      surfaceDim: surfaceDim,
      surfaceBright: surfaceBright,
      containerLowest: containerLowest,
      containerLow: containerLow,
      container: container,
      containerHigh: containerHigh,
      containerHighest: containerHighest,
      outline: outline,
      outlineVariant: outlineVariant,
      inverseSurface: inverseSurface,
      onInverseSurface: onInverseSurface,
    );
  }
}

/// A thin vertical line instead of the default filled circle for slider
/// thumbs.
class _LineSliderThumbShape extends SliderComponentShape {
  const _LineSliderThumbShape();

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) => const Size(6, 24);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final color = sliderTheme.thumbColor ?? const Color(0xFF000000);
    final height = 18 + 6 * activationAnimation.value;
    final rect = Rect.fromCenter(center: center, width: 3.5, height: height);
    context.canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(2)),
      Paint()..color = color,
    );
  }
}
