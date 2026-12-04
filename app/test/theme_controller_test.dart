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
  });
}
