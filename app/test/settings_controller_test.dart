import 'package:dockyard/core/config/preferences.dart';
import 'package:dockyard/core/config/session_controller.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('migrates legacy single-connection settings into a session', () async {
    final preferences = MemoryPreferences({
      'dockyard.server_url': 'http://192.168.1.20:8080/',
      'dockyard.admin_token': '0123456789abcdef',
    });
    final controller = SessionController(preferences);
    addTearDown(controller.dispose);

    expect(
      controller.state.active.settings.serverUrl,
      'http://192.168.1.20:8080',
    );
    expect(controller.state.active.settings.adminToken, '0123456789abcdef');
  });
}
