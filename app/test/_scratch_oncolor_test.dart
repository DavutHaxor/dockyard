import 'package:dockyard/core/theme/app_theme.dart';
import 'package:dockyard/core/theme/theme_settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

String hex(Color c) =>
    '#${c.toARGB32().toRadixString(16).padLeft(8, '0').toUpperCase()}';

void main() {
  test('on colors', () {
    for (final brightness in Brightness.values) {
      for (final choice in ThemePalette.colors) {
        final theme = AppTheme.build(
          brightness: brightness,
          background: ThemePalette.defaultBackground.seed,
          accent: choice.seed,
          accentIntensity: 1,
        );
        final scheme = theme.colorScheme;
        // ignore: avoid_print
        print(
          '${brightness.name} ${choice.id}: primary=${hex(scheme.primary)} '
          'on=${hex(scheme.onPrimary)} lum=${scheme.primary.computeLuminance().toStringAsFixed(3)}',
        );
      }
    }
  });
}
