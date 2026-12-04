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
  });

  final ThemeColorChoice background;
  final ThemeColorChoice accent;

  AppThemeState copyWith({
    ThemeColorChoice? background,
    ThemeColorChoice? accent,
  }) => AppThemeState(
    background: background ?? this.background,
    accent: accent ?? this.accent,
  );
}

/// Curated background and accent colors offered in Settings.
abstract final class ThemePalette {
  static const defaultBackground = ThemeColorChoice(
    id: 'ocean',
    label: 'Ocean blue',
    seed: Color(0xFF2563EB),
  );

  static const defaultAccent = ThemeColorChoice(
    id: 'blue',
    label: 'Blue',
    seed: Color(0xFF3B82F6),
  );

  static const backgrounds = <ThemeColorChoice>[
    defaultBackground,
    ThemeColorChoice(id: 'sky', label: 'Sky', seed: Color(0xFF0EA5E9)),
    ThemeColorChoice(id: 'teal', label: 'Teal', seed: Color(0xFF0D9488)),
    ThemeColorChoice(id: 'emerald', label: 'Emerald', seed: Color(0xFF059669)),
    ThemeColorChoice(id: 'olive', label: 'Olive', seed: Color(0xFF65A30D)),
    ThemeColorChoice(id: 'sand', label: 'Sand', seed: Color(0xFFCA8A04)),
    ThemeColorChoice(id: 'coral', label: 'Coral', seed: Color(0xFFEA580C)),
    ThemeColorChoice(id: 'rose', label: 'Rose', seed: Color(0xFFE11D48)),
    ThemeColorChoice(id: 'orchid', label: 'Orchid', seed: Color(0xFFC026D3)),
    ThemeColorChoice(id: 'violet', label: 'Violet', seed: Color(0xFF7C3AED)),
    ThemeColorChoice(id: 'indigo', label: 'Indigo', seed: Color(0xFF4F46E5)),
    ThemeColorChoice(
      id: 'graphite',
      label: 'Graphite',
      seed: Color(0xFF475569),
    ),
  ];

  static const accents = <ThemeColorChoice>[
    defaultAccent,
    ThemeColorChoice(id: 'cyan', label: 'Cyan', seed: Color(0xFF06B6D4)),
    ThemeColorChoice(id: 'teal', label: 'Teal', seed: Color(0xFF14B8A6)),
    ThemeColorChoice(id: 'green', label: 'Green', seed: Color(0xFF22C55E)),
    ThemeColorChoice(id: 'lime', label: 'Lime', seed: Color(0xFF84CC16)),
    ThemeColorChoice(id: 'amber', label: 'Amber', seed: Color(0xFFF59E0B)),
    ThemeColorChoice(id: 'orange', label: 'Orange', seed: Color(0xFFF97316)),
    ThemeColorChoice(id: 'red', label: 'Red', seed: Color(0xFFEF4444)),
    ThemeColorChoice(id: 'pink', label: 'Pink', seed: Color(0xFFEC4899)),
    ThemeColorChoice(id: 'purple', label: 'Purple', seed: Color(0xFFA855F7)),
    ThemeColorChoice(id: 'indigo', label: 'Indigo', seed: Color(0xFF6366F1)),
    ThemeColorChoice(id: 'slate', label: 'Slate', seed: Color(0xFF64748B)),
  ];

  static ThemeColorChoice background(String? id) =>
      _find(backgrounds, id, defaultBackground);

  static ThemeColorChoice accent(String? id) =>
      _find(accents, id, defaultAccent);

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
