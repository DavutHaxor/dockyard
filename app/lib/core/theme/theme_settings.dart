import 'package:material_ui/material_ui.dart';

/// One selectable color in the appearance settings.
class ThemeColorChoice {
  const ThemeColorChoice({
    required this.id,
    required this.label,
    required this.seed,
  });

  final String id;
  final String label;
  final Color seed;
}

/// The app-wide appearance selection.
class AppThemeState {
  const AppThemeState({
    this.background = ThemePalette.defaultBackground,
    this.accent = ThemePalette.defaultAccent,
    this.backgroundIntensity = defaultBackgroundIntensity,
    this.accentIntensity = defaultAccentIntensity,
  });

  /// Chromatic backgrounds max out at `0.25`; black spans `0` to `1`, while
  /// white spans `0.6` to `1`. Each range has six slider stops.
  static const defaultBackgroundIntensity = 0.20;
  static const maxBackgroundIntensity = 0.25;
  static const backgroundIntensityDivisions = 5;
  static const maxNeutralBackgroundIntensity = 1.0;
  static const minWhiteBackgroundIntensity = 0.60;

  static double minBackgroundIntensityFor(ThemeColorChoice color) =>
      color.id == ThemePalette.white.id ? minWhiteBackgroundIntensity : 0.0;

  static double maxBackgroundIntensityFor(ThemeColorChoice color) =>
      color.id == ThemePalette.black.id || color.id == ThemePalette.white.id
      ? maxNeutralBackgroundIntensity
      : maxBackgroundIntensity;

  static int backgroundIntensityDivisionsFor(ThemeColorChoice color) =>
      backgroundIntensityDivisions;

  static bool isDisallowedColorPair(
    ThemeColorChoice background,
    ThemeColorChoice accent,
  ) =>
      background.id == accent.id &&
      (background.id == ThemePalette.black.id ||
          background.id == ThemePalette.white.id);

  /// How vivid the accent is. `0` keeps the current soft Material tone and
  /// `1` uses the full seed color. The slider exposes three stops:
  /// `0`, `0.5`, and `1`.
  static const defaultAccentIntensity = 1.0;
  static const maxAccentIntensity = 1.0;
  static const accentIntensityDivisions = 2;

  final ThemeColorChoice background;
  final ThemeColorChoice accent;
  final double backgroundIntensity;
  final double accentIntensity;

  AppThemeState copyWith({
    ThemeColorChoice? background,
    ThemeColorChoice? accent,
    double? backgroundIntensity,
    double? accentIntensity,
  }) => AppThemeState(
    background: background ?? this.background,
    accent: accent ?? this.accent,
    backgroundIntensity: backgroundIntensity ?? this.backgroundIntensity,
    accentIntensity: accentIntensity ?? this.accentIntensity,
  );
}

/// Curated colors offered in Settings, ordered as a blue-to-purple gradient
/// followed by neutral black and white swatches.
abstract final class ThemePalette {
  static const blue = ThemeColorChoice(
    id: 'blue',
    label: 'Blue',
    seed: Color(0xFF2563EB),
  );

  static const cyan = ThemeColorChoice(
    id: 'cyan',
    label: 'Cyan',
    seed: Color(0xFF06B6D4),
  );

  static const teal = ThemeColorChoice(
    id: 'teal',
    label: 'Teal',
    seed: Color(0xFF0D9488),
  );

  static const emerald = ThemeColorChoice(
    id: 'emerald',
    label: 'Emerald',
    seed: Color(0xFF10B981),
  );

  static const lime = ThemeColorChoice(
    id: 'lime',
    label: 'Lime',
    seed: Color(0xFF84CC16),
  );

  static const amber = ThemeColorChoice(
    id: 'amber',
    label: 'Amber',
    seed: Color(0xFFF59E0B),
  );

  static const orange = ThemeColorChoice(
    id: 'orange',
    label: 'Orange',
    seed: Color(0xFFF97316),
  );

  static const red = ThemeColorChoice(
    id: 'red',
    label: 'Red',
    seed: Color(0xFFEF4444),
  );

  static const rose = ThemeColorChoice(
    id: 'rose',
    label: 'Rose',
    seed: Color(0xFFF43F5E),
  );

  static const pink = ThemeColorChoice(
    id: 'pink',
    label: 'Pink',
    seed: Color(0xFFEC4899),
  );

  static const purple = ThemeColorChoice(
    id: 'purple',
    label: 'Purple',
    seed: Color(0xFFA855F7),
  );

  static const black = ThemeColorChoice(
    id: 'black',
    label: 'Black',
    seed: Color(0xFF000000),
  );

  static const white = ThemeColorChoice(
    id: 'white',
    label: 'White',
    seed: Color(0xFFFFFFFF),
  );

  static const colors = <ThemeColorChoice>[
    blue,
    cyan,
    teal,
    emerald,
    lime,
    amber,
    orange,
    red,
    rose,
    pink,
    purple,
    black,
    white,
  ];

  static const defaultBackground = blue;
  static const defaultAccent = blue;

  static ThemeColorChoice background(String? id) =>
      _find(colors, id, defaultBackground);

  static ThemeColorChoice accent(String? id) =>
      _find(colors, id, defaultAccent);

  static ThemeColorChoice _find(
    List<ThemeColorChoice> choices,
    String? id,
    ThemeColorChoice fallback,
  ) {
    if (id != null) {
      for (final choice in choices) {
        if (choice.id == id) return choice;
      }
    }
    return fallback;
  }
}
