import 'package:dockyard/core/config/preferences.dart';
import 'package:dockyard/core/config/visibility_controller.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('shows the server URL and hides the token by default', () {
    final controller = FieldVisibilityController(MemoryPreferences());
    addTearDown(controller.dispose);

    expect(controller.state.showServerUrl, isTrue);
    expect(controller.state.showAdminToken, isFalse);
  });

  test('persists and restores field visibility', () async {
    final preferences = MemoryPreferences();
    final controller = FieldVisibilityController(preferences);
    addTearDown(controller.dispose);

    await controller.setShowServerUrl(false);
    await controller.setShowAdminToken(true);

    expect(controller.state.showServerUrl, isFalse);
    expect(controller.state.showAdminToken, isTrue);
    expect(preferences.read(ConfigKeys.visibility), {
      'serverUrl': false,
      'adminToken': true,
    });

    final restored = FieldVisibilityController(preferences);
    addTearDown(restored.dispose);
    expect(restored.state.showServerUrl, isFalse);
    expect(restored.state.showAdminToken, isTrue);
  });

  test('falls back to defaults for malformed stored values', () {
    final controller = FieldVisibilityController(
      MemoryPreferences({
        ConfigKeys.visibility: {'serverUrl': 'yes', 'adminToken': 1},
      }),
    );
    addTearDown(controller.dispose);

    expect(controller.state.showServerUrl, isTrue);
    expect(controller.state.showAdminToken, isFalse);
  });
}
