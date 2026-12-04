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

    expect(controller.state.background.id, 'ocean');
    expect(controller.state.accent.id, 'blue');
  });

  test('persists the selected background and accent', () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final controller = ThemeController(preferences);
    addTearDown(controller.dispose);

    final background = ThemePalette.backgrounds[3];
    final accent = ThemePalette.accents[7];
    await controller.selectBackground(background);
    await controller.selectAccent(accent);

    expect(controller.state.background.id, background.id);
    expect(controller.state.accent.id, accent.id);

    final restored = ThemeController(preferences);
    addTearDown(restored.dispose);
    expect(restored.state.background.id, background.id);
    expect(restored.state.accent.id, accent.id);
  });

  test('falls back to defaults when stored ids are unknown', () async {
    SharedPreferences.setMockInitialValues({
      'dockyard.theme.v1': '{"background":"missing","accent":"missing"}',
    });
    final preferences = await SharedPreferences.getInstance();
    final controller = ThemeController(preferences);
    addTearDown(controller.dispose);

    expect(controller.state.background.id, 'ocean');
    expect(controller.state.accent.id, 'blue');
  });

  test('accent and background independently affect the theme', () {
    final blue = AppTheme.build(
      brightness: Brightness.light,
      background: ThemePalette.defaultBackground.seed,
      accent: ThemePalette.defaultAccent.seed,
    );
    final rose = AppTheme.build(
      brightness: Brightness.light,
      background: ThemePalette.backgrounds[7].seed,
      accent: ThemePalette.accents[7].seed,
    );

    expect(blue.colorScheme.primary, isNot(rose.colorScheme.primary));
    expect(blue.colorScheme.surface, isNot(rose.colorScheme.surface));
  });
}
