import 'dart:convert';
import 'dart:io';

import 'package:dockyard/core/config/preferences.dart';
import 'package:flutter_test/flutter_test.dart';

const _legacySessions =
    '{"active":"default","sessions":[{"id":"default","name":"Main",'
    '"server_url":"http://192.168.1.20:8080","admin_token":"0123456789abcdef"}]}';
const _legacyTheme =
    '{"background":"blue","accent":"red","backgroundIntensity":0.15,'
    '"accentIntensity":0.5}';

void main() {
  late Directory directory;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('dockyard-preferences-');
  });

  tearDown(() {
    if (directory.existsSync()) directory.deleteSync(recursive: true);
  });

  test('persists named sections as formatted JSON', () async {
    final file = File('${directory.path}/dockyard/settings.json');
    final preferences = await FilePreferences.load(file: file);

    await preferences.write({
      ConfigKeys.activeSession: 'default',
      ConfigKeys.sessions: [
        {'id': 'default', 'name': 'Main'},
      ],
      ConfigKeys.theme: {'accent': 'amber'},
    });

    expect(file.existsSync(), isTrue);
    final stored = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    expect(stored[ConfigKeys.version], FilePreferences.configVersion);
    expect(stored[ConfigKeys.activeSession], 'default');
    expect(stored[ConfigKeys.sessions], [
      {'id': 'default', 'name': 'Main'},
    ]);
    expect(stored[ConfigKeys.theme], {'accent': 'amber'});

    final reloaded = await FilePreferences.load(file: file);
    expect(reloaded.read(ConfigKeys.sessions), [
      {'id': 'default', 'name': 'Main'},
    ]);
    expect(reloaded.read(ConfigKeys.theme), {'accent': 'amber'});
  });

  test('migrates legacy shared_preferences keys into sections', () async {
    final file = File('${directory.path}/dockyard/settings.json');
    final legacy = File('${directory.path}/legacy/shared_preferences.json');
    legacy.createSync(recursive: true);
    legacy.writeAsStringSync(
      jsonEncode({
        'flutter.dockyard.sessions.v2': _legacySessions,
        'flutter.dockyard.theme.v1': _legacyTheme,
        'unrelated': 'ignored',
      }),
    );

    final preferences = await FilePreferences.load(
      file: file,
      legacyFiles: [legacy],
    );

    expect(preferences.read(ConfigKeys.activeSession), 'default');
    expect(preferences.read(ConfigKeys.sessions), isA<List>());
    expect(preferences.read(ConfigKeys.theme), {
      'background': 'blue',
      'accent': 'red',
      'backgroundIntensity': 0.15,
      'accentIntensity': 0.5,
    });
    expect(preferences.read('unrelated'), isNull);

    final stored = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    expect(stored.containsKey('dockyard.sessions.v2'), isFalse);
    expect(stored[ConfigKeys.sessions], isA<List>());
  });

  test('upgrades the previous flat settings.json format', () async {
    final file = File('${directory.path}/dockyard/settings.json');
    file.createSync(recursive: true);
    file.writeAsStringSync(
      jsonEncode({
        'dockyard.sessions.v2': _legacySessions,
        'dockyard.theme.v1': _legacyTheme,
      }),
    );

    final preferences = await FilePreferences.load(file: file);

    expect(preferences.read(ConfigKeys.activeSession), 'default');
    expect(preferences.read(ConfigKeys.sessions), isA<List>());
    expect((preferences.read(ConfigKeys.theme)! as Map)['accent'], 'red');

    final stored = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    expect(stored.containsKey('dockyard.sessions.v2'), isFalse);
    expect(stored[ConfigKeys.version], FilePreferences.configVersion);
  });

  test(
    'does not overwrite an existing structured file with legacy data',
    () async {
      final file = File('${directory.path}/dockyard/settings.json');
      file.createSync(recursive: true);
      file.writeAsStringSync(
        jsonEncode({
          ConfigKeys.version: 1,
          ConfigKeys.theme: {'accent': 'new'},
        }),
      );

      final legacy = File('${directory.path}/legacy/shared_preferences.json');
      legacy.createSync(recursive: true);
      legacy.writeAsStringSync(
        jsonEncode({'flutter.dockyard.theme.v1': _legacyTheme}),
      );

      final preferences = await FilePreferences.load(
        file: file,
        legacyFiles: [legacy],
      );

      expect(preferences.read(ConfigKeys.theme), {'accent': 'new'});
    },
  );

  test('defaults to the XDG config home on Linux', () async {
    if (!Platform.isLinux || Platform.environment['HOME'] == null) return;

    final file = await FilePreferences.defaultFile();
    final xdgHome = Platform.environment['XDG_CONFIG_HOME'];
    final home = Platform.environment['HOME'];
    final base = xdgHome != null && xdgHome.trim().isNotEmpty
        ? xdgHome
        : '$home/.config';

    expect(file.path, '$base/dockyard/settings.json');
  });
}
