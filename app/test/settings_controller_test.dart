import 'package:dockyard/core/config/session_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('migrates legacy single-connection settings into a session', () async {
    SharedPreferences.setMockInitialValues({
      'dockyard.server_url': 'http://192.168.1.20:8080/',
      'dockyard.admin_token': '0123456789abcdef',
    });
    final preferences = await SharedPreferences.getInstance();
    final controller = SessionController(preferences);
    addTearDown(controller.dispose);

    expect(
      controller.state.active.settings.serverUrl,
      'http://192.168.1.20:8080',
    );
    expect(controller.state.active.settings.adminToken, '0123456789abcdef');
  });
}
