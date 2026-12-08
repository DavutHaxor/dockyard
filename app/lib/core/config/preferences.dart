import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Top-level sections of the Dockyard settings document.
abstract final class ConfigKeys {
  static const version = 'version';
  static const sessions = 'sessions';
  static const activeSession = 'activeSession';
  static const theme = 'theme';
  static const visibility = 'visibility';
}

/// Minimal document store for settings that must be available synchronously
/// when the app starts.
///
/// Dockyard keeps its configuration in a single human-readable JSON document
/// so it is easy to inspect, back up, or edit by hand.
abstract interface class Preferences {
  Object? read(String key);

  Future<void> write(Map<String, Object?> values);
}

/// In-memory [Preferences] implementation for tests.
class MemoryPreferences implements Preferences {
  MemoryPreferences([Map<String, Object?>? initialValues])
    : _values = {...?initialValues};

  final Map<String, Object?> _values;

  @override
  Object? read(String key) => _values[key];

  @override
  Future<void> write(Map<String, Object?> values) async {
    _values.addAll(values);
  }
}

/// JSON-backed [Preferences] stored in the user's XDG config directory.
///
/// On Linux this is `$XDG_CONFIG_HOME/dockyard/settings.json` and defaults to
/// `~/.config/dockyard/settings.json`. Older flat `shared_preferences` data is
/// imported automatically the first time the new file is created.
class FilePreferences implements Preferences {
  FilePreferences._(this.file, this._values);

  static const configVersion = 1;
  static const configDirectoryName = 'dockyard';
  static const configFileName = 'settings.json';
  static const _legacyAppId = 'dev.dockyard.dockyard';
  static const _legacyFileName = 'shared_preferences.json';
  static const _legacyKeyPrefix = 'flutter.';

  // Keys used by the previous flat settings document.
  static const _legacySessionsKey = 'dockyard.sessions.v2';
  static const _legacyThemeKey = 'dockyard.theme.v1';
  static const _legacyServerUrlKey = 'dockyard.server_url';
  static const _legacyAdminTokenKey = 'dockyard.admin_token';

  final File file;
  final Map<String, Object?> _values;
  Future<void> _pendingWrite = Future<void>.value();

  /// Loads the settings document, upgrading the previous flat format or the
  /// old `shared_preferences` file when needed.
  static Future<FilePreferences> load({
    File? file,
    Iterable<File>? legacyFiles,
  }) async {
    final target = file ?? await defaultFile();
    var values = await _read(target);
    if (values.isEmpty) {
      values = await _readLegacy(legacyFiles);
    }

    final upgraded = _upgradeLegacy(values);
    if (upgraded != null) {
      final preferences = FilePreferences._(target, upgraded);
      await preferences._flush();
      return preferences;
    }

    return FilePreferences._(target, {
      ConfigKeys.version: configVersion,
      ...values,
    });
  }

  /// Resolves `settings.json` under the XDG config home.
  static Future<File> defaultFile() async {
    final configHome = _environment('XDG_CONFIG_HOME');
    if (configHome != null) {
      return File('$configHome/$configDirectoryName/$configFileName');
    }

    final home = _environment('HOME');
    if (Platform.isLinux && home != null) {
      return File('$home/.config/$configDirectoryName/$configFileName');
    }

    final support = await getApplicationSupportDirectory();
    return File('${support.path}/$configFileName');
  }

  @override
  Object? read(String key) => _values[key];

  @override
  Future<void> write(Map<String, Object?> values) {
    _values.addAll(values);
    final write = _pendingWrite.then((_) => _flush());
    _pendingWrite = write.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return write;
  }

  Future<void> _flush() async {
    final parent = file.parent;
    if (!await parent.exists()) {
      await parent.create(recursive: true);
    }

    final encoded = const JsonEncoder.withIndent('  ').convert(_values);
    final temporary = File('${file.path}.tmp');
    await temporary.writeAsString('$encoded\n', flush: true);
    await temporary.rename(file.path);
  }

  static Future<Map<String, Object?>> _read(File file) async {
    try {
      if (!await file.exists()) return {};
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return {};
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      return Map<String, Object?>.from(decoded);
    } on Object catch (error) {
      debugPrint('Dockyard: could not read ${file.path}: $error');
      return {};
    }
  }

  /// Reads the old `shared_preferences.json` and strips the `flutter.` prefix
  /// that the plugin added to every key.
  static Future<Map<String, Object?>> _readLegacy(
    Iterable<File>? provided,
  ) async {
    final candidates = <File>[...?provided];

    if (provided == null) {
      final home = _environment('HOME');
      final dataHome =
          _environment('XDG_DATA_HOME') ??
          (Platform.isLinux && home != null ? '$home/.local/share' : null);
      if (dataHome != null) {
        candidates.add(File('$dataHome/$_legacyAppId/$_legacyFileName'));
      }

      try {
        final support = await getApplicationSupportDirectory();
        candidates.add(File('${support.path}/$_legacyFileName'));
      } on Object {
        // path_provider is unavailable; the XDG path above is enough on Linux.
      }
    }

    for (final legacy in candidates) {
      final stored = await _read(legacy);
      if (stored.isEmpty) continue;

      final migrated = <String, Object?>{};
      for (final entry in stored.entries) {
        final key = entry.key.startsWith(_legacyKeyPrefix)
            ? entry.key.substring(_legacyKeyPrefix.length)
            : entry.key;
        if (key.startsWith('dockyard.')) {
          migrated[key] = entry.value;
        }
      }
      if (migrated.isNotEmpty) return migrated;
    }

    return {};
  }

  /// Converts the previous flat key/value document into named sections.
  ///
  /// Returns `null` when [values] is already in the current format.
  static Map<String, Object?>? _upgradeLegacy(Map<String, Object?> values) {
    if (values.containsKey(ConfigKeys.sessions) ||
        values.containsKey(ConfigKeys.theme)) {
      return null;
    }

    final hasLegacySessions = values.containsKey(_legacySessionsKey);
    final hasLegacyTheme = values.containsKey(_legacyThemeKey);
    final hasLegacyConnection =
        values.containsKey(_legacyServerUrlKey) ||
        values.containsKey(_legacyAdminTokenKey);
    if (!hasLegacySessions && !hasLegacyTheme && !hasLegacyConnection) {
      return null;
    }

    final result = <String, Object?>{ConfigKeys.version: configVersion};

    final legacySessions = _decodeObject(values[_legacySessionsKey]);
    if (legacySessions != null) {
      final sessions = legacySessions['sessions'];
      if (sessions is List) {
        result[ConfigKeys.sessions] = [
          for (final session in sessions)
            if (session is Map) Map<String, Object?>.from(session),
        ];
      }
      final active = legacySessions['active'];
      if (active is String && active.isNotEmpty) {
        result[ConfigKeys.activeSession] = active;
      }
    }

    if (!result.containsKey(ConfigKeys.sessions) && hasLegacyConnection) {
      final serverUrl = values[_legacyServerUrlKey];
      final adminToken = values[_legacyAdminTokenKey];
      result[ConfigKeys.sessions] = [
        {
          'id': 'default',
          'name': 'Dockyard',
          if (serverUrl is String) 'server_url': serverUrl,
          if (adminToken is String) 'admin_token': adminToken,
        },
      ];
      result[ConfigKeys.activeSession] = 'default';
    }

    final theme = _decodeObject(values[_legacyThemeKey]);
    if (theme != null) {
      result[ConfigKeys.theme] = theme;
    }

    return result;
  }

  static Map<String, Object?>? _decodeObject(Object? raw) {
    if (raw is! String || raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map ? Map<String, Object?>.from(decoded) : null;
    } on FormatException {
      return null;
    }
  }

  static String? _environment(String name) {
    final value = Platform.environment[name]?.trim();
    return value == null || value.isEmpty ? null : value;
  }
}
