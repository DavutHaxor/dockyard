import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'preferences.dart';
import 'session.dart';
import 'settings.dart';
import '../state/navigation.dart';

const _legacyServerUrlKey = 'dockyard.server_url';
const _legacyAdminTokenKey = 'dockyard.admin_token';

/// A main session tab or a temporary section tab backed by a main session.
class SessionTab {
  const SessionTab({
    required this.id,
    required this.sessionId,
    required this.isMain,
    this.selectedSection = AppSection.overview,
  });

  final String id;
  final String sessionId;
  final bool isMain;
  final AppSection selectedSection;

  SessionTab copyWith({AppSection? selectedSection}) => SessionTab(
    id: id,
    sessionId: sessionId,
    isMain: isMain,
    selectedSection: selectedSection ?? this.selectedSection,
  );
}

/// Main sessions, temporary section tabs, and the active session context.
class SessionState {
  const SessionState({
    required this.sessions,
    required this.tabs,
    required this.activeId,
    required this.activeTabId,
  }) : assert(sessions.length > 0),
       assert(tabs.length > 0);

  final List<DockyardSession> sessions;
  final List<SessionTab> tabs;

  /// The main session whose settings and live connection back the active tab.
  final String activeId;
  final String activeTabId;

  DockyardSession get active {
    for (final session in sessions) {
      if (session.id == activeId) return session;
    }
    return sessions.first;
  }

  SessionTab get activeTab {
    for (final tab in tabs) {
      if (tab.id == activeTabId) return tab;
    }
    return tabs.first;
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

  SessionTab? tabById(String id) {
    for (final tab in tabs) {
      if (tab.id == id) return tab;
    }
    return null;
  }
}

/// Owns the session list and persists it to local preferences.
///
/// The original single-connection settings are migrated into the first session
/// so existing installs keep working without re-entering their token.
class SessionController extends StateNotifier<SessionState> {
  SessionController(this._preferences) : super(_load(_preferences));

  final Preferences _preferences;
  Future<void> _pendingWrite = Future<void>.value();

  static SessionState _load(Preferences preferences) {
    final rawSessions = preferences.read(ConfigKeys.sessions);
    if (rawSessions is List) {
      final sessions = <DockyardSession>[];
      for (final item in rawSessions) {
        if (item is! Map) continue;
        try {
          sessions.add(
            DockyardSession.fromJson(Map<String, dynamic>.from(item)),
          );
        } on FormatException {
          // Skip a malformed entry but keep the rest of the sessions.
        }
      }
      if (sessions.isNotEmpty) {
        final rawActive = preferences.read(ConfigKeys.activeSession);
        final activeId = sessions.any((session) => session.id == rawActive)
            ? rawActive as String
            : sessions.first.id;
        return SessionState(
          sessions: sessions,
          tabs: _mainTabs(sessions),
          activeId: activeId,
          activeTabId: activeId,
        );
      }
    }

    final legacyServerUrl = preferences.read(_legacyServerUrlKey);
    final legacyAdminToken = preferences.read(_legacyAdminTokenKey);
    final legacySettings = DockyardSettings(
      serverUrl: legacyServerUrl is String
          ? legacyServerUrl
          : DockyardSettings.defaultServerUrl,
      adminToken: legacyAdminToken is String ? legacyAdminToken : '',
    ).normalized();
    final session = DockyardSession(
      id: 'default',
      name: 'Dockyard',
      settings: legacySettings,
    );
    return SessionState(
      sessions: [session],
      tabs: _mainTabs([session]),
      activeId: session.id,
      activeTabId: session.id,
    );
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
      tabs: [
        ...state.tabs,
        SessionTab(id: session.id, sessionId: session.id, isMain: true),
      ],
      activeId: session.id,
      activeTabId: session.id,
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
    state = SessionState(
      sessions: sessions,
      tabs: state.tabs,
      activeId: state.activeId,
      activeTabId: state.activeTabId,
    );
    await _persist();
  }

  Future<void> saveSettings(String id, DockyardSettings settings) =>
      updateSession(id, settings: settings);

  Future<void> rename(String id, String name) => updateSession(id, name: name);

  /// Selects a tab and persists the new active tab.
  Future<void> select(String id) => selectTab(id);

  Future<void> selectTab(String tabId) async {
    final tab = state.tabById(tabId);
    if (tab == null || tab.id == state.activeTabId) return;
    state = SessionState(
      sessions: state.sessions,
      tabs: state.tabs,
      activeId: tab.sessionId,
      activeTabId: tab.id,
    );
    await _persist();
  }

  void setTabSection(String tabId, AppSection section) {
    final tab = state.tabById(tabId);
    if (tab == null || tab.selectedSection == section) return;
    state = SessionState(
      sessions: state.sessions,
      tabs: [
        for (final item in state.tabs)
          if (item.id == tabId)
            item.copyWith(selectedSection: section)
          else
            item,
      ],
      activeId: state.activeId,
      activeTabId: state.activeTabId,
    );
  }

  Future<void> reorderTabs(int oldIndex, int newIndex) async {
    if (oldIndex < 0 ||
        oldIndex >= state.tabs.length ||
        newIndex < 0 ||
        newIndex >= state.tabs.length ||
        oldIndex == newIndex) {
      return;
    }

    final tabs = [...state.tabs];
    final tab = tabs.removeAt(oldIndex);
    tabs.insert(newIndex, tab);

    var mainIndex = 0;
    var mainOrderChanged = false;
    final sessionsById = {
      for (final session in state.sessions) session.id: session,
    };
    final sessions = <DockyardSession>[];
    for (final item in tabs) {
      if (!item.isMain) continue;
      if (state.sessions[mainIndex].id != item.sessionId) {
        mainOrderChanged = true;
      }
      sessions.add(sessionsById[item.sessionId]!);
      mainIndex++;
    }

    state = SessionState(
      sessions: sessions,
      tabs: tabs,
      activeId: state.activeId,
      activeTabId: state.activeTabId,
    );
    if (mainOrderChanged) await _persist();
  }

  Future<SessionTab> addSubTab(String sessionId, AppSection section) async {
    if (state.sessionById(sessionId) == null) {
      throw StateError(
        'Cannot open a section for missing session "$sessionId".',
      );
    }

    final tab = SessionTab(
      id: _newId(),
      sessionId: sessionId,
      isMain: false,
      selectedSection: section,
    );
    final tabs = [...state.tabs];
    final parentIndex = tabs.indexWhere((item) => item.id == sessionId);
    var insertIndex = parentIndex + 1;
    while (insertIndex < tabs.length &&
        tabs[insertIndex].sessionId == sessionId &&
        !tabs[insertIndex].isMain) {
      insertIndex++;
    }
    tabs.insert(insertIndex, tab);

    state = SessionState(
      sessions: state.sessions,
      tabs: tabs,
      activeId: sessionId,
      activeTabId: tab.id,
    );
    await _persist();
    return tab;
  }

  Future<void> removeTab(String tabId) async {
    final tab = state.tabById(tabId);
    if (tab == null) return;
    if (tab.isMain) {
      await remove(tab.sessionId);
      return;
    }

    final oldIndex = state.tabs.indexOf(tab);
    final tabs = [...state.tabs]..removeAt(oldIndex);
    final activeTabId = state.activeTabId == tabId
        ? _tabBeforeRemoval(tabs, oldIndex).id
        : state.activeTabId;
    final activeTab = tabs.firstWhere((item) => item.id == activeTabId);
    state = SessionState(
      sessions: state.sessions,
      tabs: tabs,
      activeId: activeTab.sessionId,
      activeTabId: activeTab.id,
    );
    await _persist();
  }

  Future<void> remove(String id) async {
    if (state.sessions.length <= 1) return;
    final index = state.indexOf(id);
    if (index < 0) return;

    final sessions = [...state.sessions]..removeAt(index);
    final tabIndex = state.tabs.indexWhere((tab) => tab.id == id);
    final tabs = state.tabs
        .where((tab) => tab.sessionId != id)
        .toList(growable: false);
    final activeTabId = state.activeId == id
        ? _tabBeforeRemoval(tabs, tabIndex).id
        : state.activeTabId;
    final activeTab = tabs.firstWhere((tab) => tab.id == activeTabId);
    state = SessionState(
      sessions: sessions,
      tabs: tabs,
      activeId: activeTab.sessionId,
      activeTabId: activeTab.id,
    );
    await _persist();
  }

  SessionTab _tabBeforeRemoval(List<SessionTab> tabs, int oldIndex) {
    final index = (oldIndex - 1).clamp(0, tabs.length - 1);
    return tabs[index];
  }

  Future<void> _persist() {
    final payload = <String, Object?>{
      ConfigKeys.activeSession: state.activeId,
      ConfigKeys.sessions: [
        for (final session in state.sessions) session.toJson(),
      ],
    };

    final write = _pendingWrite.then((_) => _preferences.write(payload));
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
    while (state.sessionById(id) != null || state.tabById(id) != null) {
      suffix++;
      id = 'session-$timestamp-$suffix';
    }
    return id;
  }

  static List<SessionTab> _mainTabs(List<DockyardSession> sessions) => [
    for (final session in sessions)
      SessionTab(id: session.id, sessionId: session.id, isMain: true),
  ];
}

final preferencesProvider = Provider<Preferences>((ref) {
  throw UnimplementedError('preferencesProvider must be overridden in main()');
});

final sessionControllerProvider =
    StateNotifierProvider<SessionController, SessionState>(
      (ref) => SessionController(ref.watch(preferencesProvider)),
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
