import 'package:dockyard/core/theme/app_theme.dart';
import 'package:dockyard/core/theme/theme_controller.dart';
import 'package:dockyard/core/theme/theme_settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('defaults to a blue background and accent', () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final controller = ThemeController(preferences);
    addTearDown(controller.dispose);

    expect(controller.state.background.id, 'blue');
    expect(controller.state.accent.id, 'blue');
    expect(
      controller.state.backgroundIntensity,
      AppThemeState.defaultBackgroundIntensity,
    );
    expect(
      controller.state.accentIntensity,
      AppThemeState.defaultAccentIntensity,
    );
  });

  test('persists the selected colors and intensities', () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final controller = ThemeController(preferences);
    addTearDown(controller.dispose);

    final background = ThemePalette.colors[3];
    final accent = ThemePalette.colors[7];
    await controller.selectBackground(background);
    await controller.selectAccent(accent);
    await controller.setBackgroundIntensity(0.15);
    await controller.setAccentIntensity(0.5);

    expect(controller.state.background.id, background.id);
    expect(controller.state.accent.id, accent.id);
    expect(controller.state.backgroundIntensity, 0.15);
    expect(controller.state.accentIntensity, 0.5);

    final restored = ThemeController(preferences);
    addTearDown(restored.dispose);
    expect(restored.state.background.id, background.id);
    expect(restored.state.accent.id, accent.id);
    expect(restored.state.backgroundIntensity, 0.15);
    expect(restored.state.accentIntensity, 0.5);
  });

  test('quantizes intensities to the slider stops', () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final controller = ThemeController(preferences);
    addTearDown(controller.dispose);

    await controller.setBackgroundIntensity(0.13);
    await controller.setAccentIntensity(0.4);

    expect(controller.state.backgroundIntensity, 0.15);
    expect(controller.state.accentIntensity, 0.5);
  });

  test('clamps intensities to the supported range', () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final controller = ThemeController(preferences);
    addTearDown(controller.dispose);

    await controller.setBackgroundIntensity(-2);
    await controller.setAccentIntensity(4);

    expect(controller.state.backgroundIntensity, 0.0);
    expect(controller.state.accentIntensity, 1.0);
  });

  test('neutral app backgrounds can reach full black and white', () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final controller = ThemeController(preferences);
    addTearDown(controller.dispose);

    for (final background in [ThemePalette.black, ThemePalette.white]) {
      await controller.selectBackground(background);
      await controller.setBackgroundIntensity(1);
      expect(controller.state.backgroundIntensity, 1.0);
    }

    final restored = ThemeController(preferences);
    addTearDown(restored.dispose);
    expect(restored.state.background.id, 'white');
    expect(restored.state.backgroundIntensity, 1.0);

    await controller.selectBackground(ThemePalette.blue);
    await controller.setBackgroundIntensity(1);
    expect(
      controller.state.backgroundIntensity,
      AppThemeState.maxBackgroundIntensity,
    );
  });

  test('white app background uses a 60%-to-100% intensity range', () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final controller = ThemeController(preferences);
    addTearDown(controller.dispose);

    await controller.selectBackground(ThemePalette.white);
    expect(controller.state.backgroundIntensity, 0.6);

    await controller.setBackgroundIntensity(0.68);
    expect(controller.state.backgroundIntensity, closeTo(0.68, 0.000001));
    await controller.setBackgroundIntensity(0.92);
    expect(controller.state.backgroundIntensity, closeTo(0.92, 0.000001));
  });

  test('black on black and white on white selections are rejected', () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final controller = ThemeController(preferences);
    addTearDown(controller.dispose);

    await controller.selectBackground(ThemePalette.black);
    await controller.selectAccent(ThemePalette.black);
    expect(controller.state.background.id, 'black');
    expect(controller.state.accent.id, 'blue');

    await controller.selectAccent(ThemePalette.white);
    await controller.selectBackground(ThemePalette.white);
    expect(controller.state.background.id, 'black');
    expect(controller.state.accent.id, 'white');

    await controller.selectAccent(ThemePalette.blue);
    await controller.selectBackground(ThemePalette.white);
    await controller.selectAccent(ThemePalette.white);
    expect(controller.state.background.id, 'white');
    expect(controller.state.accent.id, 'blue');
  });

  test('falls back to defaults when stored ids are unknown', () async {
    SharedPreferences.setMockInitialValues({
      'dockyard.theme.v1': '{"background":"missing","accent":"missing"}',
    });
    final preferences = await SharedPreferences.getInstance();
    final controller = ThemeController(preferences);
    addTearDown(controller.dispose);

    expect(controller.state.background.id, 'blue');
    expect(controller.state.accent.id, 'blue');
  });

  test('accent and background independently affect the theme', () {
    final blue = AppTheme.build(
      brightness: Brightness.light,
      background: ThemePalette.blue.seed,
      accent: ThemePalette.blue.seed,
    );
    final rose = AppTheme.build(
      brightness: Brightness.light,
      background: ThemePalette.purple.seed,
      accent: ThemePalette.red.seed,
    );

    expect(blue.colorScheme.primary, isNot(rose.colorScheme.primary));
    expect(blue.colorScheme.surface, isNot(rose.colorScheme.surface));
  });

  test('accent intensity moves from soft to vivid', () {
    final soft = AppTheme.build(
      brightness: Brightness.light,
      background: ThemePalette.blue.seed,
      accent: ThemePalette.red.seed,
      accentIntensity: 0,
    );
    final vivid = AppTheme.build(
      brightness: Brightness.light,
      background: ThemePalette.blue.seed,
      accent: ThemePalette.red.seed,
      accentIntensity: 1,
    );

    expect(soft.colorScheme.primary, isNot(vivid.colorScheme.primary));
    expect(
      vivid.colorScheme.primary.r,
      greaterThan(vivid.colorScheme.primary.g),
    );
    expect(
      vivid.colorScheme.primary.r,
      greaterThan(vivid.colorScheme.primary.b),
    );
  });

  test('red, rose, pink, and purple button text follows accent intensity', () {
    for (final accent in [
      ThemePalette.red.seed,
      ThemePalette.rose.seed,
      ThemePalette.pink.seed,
      ThemePalette.purple.seed,
    ]) {
      final theme = AppTheme.build(
        brightness: Brightness.dark,
        background: ThemePalette.blue.seed,
        accent: accent,
        accentIntensity: 0,
      );

      expect(theme.colorScheme.onPrimary, Colors.black);

      for (final intensity in [0.5, 1.0]) {
        final vividTheme = AppTheme.build(
          brightness: Brightness.dark,
          background: ThemePalette.blue.seed,
          accent: accent,
          accentIntensity: intensity,
        );
        expect(vividTheme.colorScheme.onPrimary, Colors.white);
      }
    }
  });

  test('black and white accent colors stay true neutral accents', () {
    for (final brightness in Brightness.values) {
      for (final accent in [ThemePalette.black.seed, ThemePalette.white.seed]) {
        final theme = AppTheme.build(
          brightness: brightness,
          background: ThemePalette.blue.seed,
          accent: accent,
        );

        expect(theme.colorScheme.primary, accent);
      }
    }
    expect(
      ThemePalette.colors.map((choice) => choice.id),
      isNot(contains('sky')),
    );
    expect(ThemePalette.colors.last, ThemePalette.white);
  });

  test(
    'white accent buttons use black text and vivid black uses white text',
    () {
      for (final brightness in Brightness.values) {
        final white = AppTheme.build(
          brightness: brightness,
          background: ThemePalette.blue.seed,
          accent: ThemePalette.white.seed,
        );
        expect(white.colorScheme.onPrimary, Colors.black);

        for (final intensity in [0.5, 1.0]) {
          final black = AppTheme.build(
            brightness: brightness,
            background: ThemePalette.blue.seed,
            accent: ThemePalette.black.seed,
            accentIntensity: intensity,
          );
          expect(black.colorScheme.onPrimary, Colors.white);
        }
      }
    },
  );

  test('tooltips use app and accent colors, and buttons use a hand cursor', () {
    final theme = AppTheme.build(
      brightness: Brightness.dark,
      background: ThemePalette.black.seed,
      backgroundIntensity: 1,
      accent: ThemePalette.purple.seed,
    );
    final tooltipDecoration = theme.tooltipTheme.decoration! as BoxDecoration;
    final expectedTooltipColor = Color.alphaBlend(
      theme.colorScheme.primary.withValues(alpha: 0.82),
      theme.colorScheme.surfaceContainerHigh,
    );

    expect(tooltipDecoration.color, expectedTooltipColor);
    expect(theme.tooltipTheme.textStyle!.color, isNotNull);

    for (final style in [
      theme.filledButtonTheme.style,
      theme.outlinedButtonTheme.style,
      theme.textButtonTheme.style,
      theme.iconButtonTheme.style,
    ]) {
      expect(style!.mouseCursor!.resolve({}), SystemMouseCursors.click);
      expect(
        style.mouseCursor!.resolve({WidgetState.disabled}),
        SystemMouseCursors.basic,
      );
    }
  });

  test('a black background keeps text readable', () {
    final theme = AppTheme.build(
      brightness: Brightness.light,
      background: ThemePalette.black.seed,
      accent: ThemePalette.blue.seed,
      backgroundIntensity: 1,
    );

    expect(
      ThemeData.estimateBrightnessForColor(theme.colorScheme.surface),
      Brightness.dark,
    );
    expect(
      ThemeData.estimateBrightnessForColor(theme.colorScheme.onSurface),
      Brightness.light,
    );
    expect(theme.colorScheme.surface, ThemePalette.black.seed);

    final whiteTheme = AppTheme.build(
      brightness: Brightness.light,
      background: ThemePalette.white.seed,
      accent: ThemePalette.blue.seed,
      backgroundIntensity: 1,
    );
    expect(whiteTheme.colorScheme.surface, ThemePalette.white.seed);
  });

  test('surface variant text is bright while input hints stay muted', () {
    final theme = AppTheme.build(
      brightness: Brightness.dark,
      background: ThemePalette.blue.seed,
      accent: ThemePalette.blue.seed,
    );

    expect(theme.colorScheme.onSurfaceVariant, theme.colorScheme.onSurface);
    expect(
      theme.inputDecorationTheme.hintStyle!.color,
      isNot(theme.colorScheme.onSurface),
    );
    expect(
      theme.inputDecorationTheme.helperStyle!.color,
      isNot(theme.colorScheme.onSurface),
    );
  });
}
