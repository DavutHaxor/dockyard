import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'session.dart';
import 'settings.dart';

const _sessionsKey = 'dockyard.sessions.v2';
const _legacyServerUrlKey = 'dockyard.server_url';
const _legacyAdminTokenKey = 'dockyard.admin_token';

/// The ordered session tabs plus the currently visible session.
class SessionState {
  const SessionState({required this.sessions, required this.activeId})
    : assert(sessions.length > 0);

  final List<DockyardSession> sessions;
  final String activeId;

  DockyardSession get active {
    for (final session in sessions) {
      if (session.id == activeId) return session;
    }
    return sessions.first;
  }

  DockyardSession? sessionById(String id) {
    for (final session in sessions) {
      if (session.id == id) return session;
    }
    return null;
  }

  int indexOf(String id) {
    for (var index = 0; index < sessions.length; index++) {
      if (sessions[index].id == id) return index;
    }
    return -1;
  }
}

/// Owns the session list and persists it to local preferences.
///
/// The original single-connection settings are migrated into the first session
/// so existing installs keep working without re-entering their token.
class SessionController extends StateNotifier<SessionState> {
  SessionController(this._preferences) : super(_load(_preferences));

  final SharedPreferences _preferences;
  Future<void> _pendingWrite = Future<void>.value();

  static SessionState _load(SharedPreferences preferences) {
    final raw = preferences.getString(_sessionsKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          final rawSessions = decoded['sessions'];
          if (rawSessions is List) {
            final sessions = <DockyardSession>[];
            for (final item in rawSessions) {
              if (item is! Map<String, dynamic>) continue;
              try {
                sessions.add(DockyardSession.fromJson(item));
              } on FormatException {
                // Skip a malformed entry but keep the rest of the sessions.
              }
            }
            if (sessions.isNotEmpty) {
              final rawActive = decoded['active'];
              final activeId =
                  sessions.any((session) => session.id == rawActive)
                  ? rawActive as String
                  : sessions.first.id;
              return SessionState(sessions: sessions, activeId: activeId);
            }
          }
        }
      } on FormatException {
        // Fall through to the legacy settings migration.
      }
    }

    final legacySettings = DockyardSettings(
      serverUrl:
          preferences.getString(_legacyServerUrlKey) ??
          DockyardSettings.defaultServerUrl,
      adminToken: preferences.getString(_legacyAdminTokenKey) ?? '',
    ).normalized();
    final session = DockyardSession(id: 'default', settings: legacySettings);
    return SessionState(sessions: [session], activeId: session.id);
  }

  Future<DockyardSession> add({
    required DockyardSettings settings,
    String name = '',
  }) async {
    final session = DockyardSession(
      id: _newId(),
      name: name.trim(),
      settings: settings.normalized(),
    );
    state = SessionState(
      sessions: [...state.sessions, session],
      activeId: session.id,
    );
    await _persist();
    return session;
  }

  Future<void> updateSession(
    String id, {
    DockyardSettings? settings,
    String? name,
  }) async {
    if (state.sessionById(id) == null) return;

    final sessions = <DockyardSession>[
      for (final session in state.sessions)
        if (session.id == id)
          session.copyWith(settings: settings?.normalized(), name: name?.trim())
        else
          session,
    ];
    state = SessionState(sessions: sessions, activeId: state.activeId);
    await _persist();
  }

  Future<void> saveSettings(String id, DockyardSettings settings) =>
      updateSession(id, settings: settings);

  Future<void> rename(String id, String name) => updateSession(id, name: name);

  /// Selects a tab and persists the new active tab.
  Future<void> select(String id) async {
    if (id == state.activeId || state.sessionById(id) == null) return;
    state = SessionState(sessions: state.sessions, activeId: id);
    await _persist();
  }

  Future<void> remove(String id) async {
    if (state.sessions.length <= 1) return;
    final index = state.indexOf(id);
    if (index < 0) return;

    final sessions = [...state.sessions]..removeAt(index);
    final activeId = state.activeId == id
        ? sessions[index == 0 ? 0 : index - 1].id
        : state.activeId;
    state = SessionState(sessions: sessions, activeId: activeId);
    await _persist();
  }

  Future<void> _persist() {
    final payload = jsonEncode({
      'active': state.activeId,
      'sessions': [for (final session in state.sessions) session.toJson()],
    });

    final write = _pendingWrite.then(
      (_) => _preferences.setString(_sessionsKey, payload),
    );
    _pendingWrite = write.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return write;
  }

  String _newId() {
    final timestamp = DateTime.now().microsecondsSinceEpoch;
    var id = 'session-$timestamp';
    var suffix = 0;
    while (state.sessionById(id) != null) {
      suffix++;
      id = 'session-$timestamp-$suffix';
    }
    return id;
  }
}

final sharedPreferencesProvider = Provider<SharedPreferences>((ref) {
  throw UnimplementedError(
    'sharedPreferencesProvider must be overridden in main()',
  );
});

final sessionControllerProvider =
    StateNotifierProvider<SessionController, SessionState>(
      (ref) => SessionController(ref.watch(sharedPreferencesProvider)),
    );

final activeSessionIdProvider = Provider<String>(
  (ref) =>
      ref.watch(sessionControllerProvider.select((state) => state.activeId)),
);

const _fallbackSettings = DockyardSettings(
  serverUrl: DockyardSettings.defaultServerUrl,
  adminToken: '',
);

/// Selects one session without rebuilding when other sessions change.
final sessionProvider = Provider.family<DockyardSession?, String>(
  (ref, sessionId) => ref.watch(
    sessionControllerProvider.select((state) => state.sessionById(sessionId)),
  ),
);

final sessionSettingsProvider = Provider.family<DockyardSettings, String>(
  (ref, sessionId) =>
      ref.watch(sessionProvider(sessionId))?.settings ?? _fallbackSettings,
);

final activeSessionProvider = Provider<DockyardSession>((ref) {
  final sessionId = ref.watch(activeSessionIdProvider);
  return ref.watch(sessionProvider(sessionId)) ??
      const DockyardSession(id: 'missing', settings: _fallbackSettings);
});

final activeSettingsProvider = Provider<DockyardSettings>(
  (ref) => ref.watch(activeSessionProvider).settings,
);
