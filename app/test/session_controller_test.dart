import 'package:dockyard/core/config/preferences.dart';
import 'package:dockyard/core/config/session.dart';
import 'package:dockyard/core/config/session_controller.dart';
import 'package:dockyard/core/config/settings.dart';
import 'package:dockyard/core/state/navigation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('migrates the previous single-connection settings', () async {
    final preferences = MemoryPreferences({
      'dockyard.server_url': 'http://192.168.1.20:8080/',
      'dockyard.admin_token': '0123456789abcdef',
    });
    final controller = SessionController(preferences);
    addTearDown(controller.dispose);

    expect(controller.state.sessions, hasLength(1));
    final session = controller.state.active;
    expect(session.id, 'default');
    expect(session.settings.serverUrl, 'http://192.168.1.20:8080');
    expect(session.settings.adminToken, '0123456789abcdef');
    expect(session.settings.isConfigured, isTrue);
    expect(session.displayName, 'Dockyard');
  });

  test('adds, updates, selects, and persists sessions', () async {
    final preferences = MemoryPreferences();
    final controller = SessionController(preferences);
    addTearDown(controller.dispose);

    final first = controller.state.active;
    final added = await controller.add(
      name: '  Home lab  ',
      settings: const DockyardSettings(
        serverUrl: ' https://dockyard.example.test:8443/// ',
        adminToken: '  fedcba9876543210  ',
        warningThreshold: 60,
        criticalThreshold: 85,
        displayAccentColorOnSortedStats: true,
        processSort: ProcessSort.memory,
        processSortAscending: true,
      ),
    );

    expect(controller.state.sessions, hasLength(2));
    expect(controller.state.activeId, added.id);
    expect(added.name, 'Home lab');
    expect(added.settings.serverUrl, 'https://dockyard.example.test:8443');
    expect(added.settings.adminToken, 'fedcba9876543210');
    expect(added.settings.warningThreshold, 60);
    expect(added.settings.criticalThreshold, 85);
    expect(added.settings.displayAccentColorOnSortedStats, isTrue);
    expect(added.settings.processSort, ProcessSort.memory);
    expect(added.settings.processSortAscending, isTrue);

    await controller.updateSession(added.id, name: 'Remote');
    expect(controller.state.active.name, 'Remote');

    await controller.select(first.id);
    expect(controller.state.activeId, first.id);

    final reloaded = SessionController(preferences);
    addTearDown(reloaded.dispose);
    expect(reloaded.state.sessions, hasLength(2));
    expect(reloaded.state.activeId, first.id);
    expect(reloaded.state.sessionById(added.id)?.name, 'Remote');
    expect(
      reloaded.state.sessionById(added.id)?.settings.serverUrl,
      'https://dockyard.example.test:8443',
    );
    expect(reloaded.state.sessionById(added.id)?.settings.warningThreshold, 60);
    expect(
      reloaded.state.sessionById(added.id)?.settings.criticalThreshold,
      85,
    );
    expect(
      reloaded.state
          .sessionById(added.id)
          ?.settings
          .displayAccentColorOnSortedStats,
      isTrue,
    );
    expect(
      reloaded.state.sessionById(added.id)?.settings.processSort,
      ProcessSort.memory,
    );
    expect(
      reloaded.state.sessionById(added.id)?.settings.processSortAscending,
      isTrue,
    );
  });

  test('removes a session and keeps at least one tab', () async {
    final preferences = MemoryPreferences();
    final controller = SessionController(preferences);
    addTearDown(controller.dispose);

    final first = controller.state.active;
    final second = await controller.add(
      settings: const DockyardSettings(
        serverUrl: 'http://second.test:8080',
        adminToken: '0123456789abcdef',
      ),
    );

    await controller.remove(first.id);
    expect(controller.state.sessions, hasLength(1));
    expect(controller.state.activeId, second.id);

    await controller.remove(second.id);
    expect(controller.state.sessions, hasLength(1));
  });

  test('reorders main tabs and persists their order', () async {
    final preferences = MemoryPreferences();
    final controller = SessionController(preferences);
    addTearDown(controller.dispose);

    final first = controller.state.active;
    const emptySettings = DockyardSettings(serverUrl: '', adminToken: '');
    final second = await controller.add(settings: emptySettings);
    final third = await controller.add(settings: emptySettings);

    await controller.reorderTabs(0, 2);

    expect(controller.state.sessions.map((session) => session.id), [
      second.id,
      third.id,
      first.id,
    ]);
    expect(controller.state.tabs.map((tab) => tab.id), [
      second.id,
      third.id,
      first.id,
    ]);

    final reloaded = SessionController(preferences);
    addTearDown(reloaded.dispose);
    expect(reloaded.state.sessions.map((session) => session.id), [
      second.id,
      third.id,
      first.id,
    ]);
  });

  test(
    'subtabs share a session and close without removing the main session',
    () async {
      final preferences = MemoryPreferences();
      final controller = SessionController(preferences);
      addTearDown(controller.dispose);

      final main = controller.state.active;
      final subtab = await controller.addSubTab(main.id, AppSection.metrics);

      expect(controller.state.sessions, hasLength(1));
      expect(controller.state.tabs, hasLength(2));
      expect(controller.state.activeId, main.id);
      expect(controller.state.activeTabId, subtab.id);
      expect(subtab.sessionId, main.id);
      expect(subtab.isMain, isFalse);
      expect(subtab.selectedSection, AppSection.metrics);

      controller.setTabSection(subtab.id, AppSection.containers);
      expect(
        controller.state.tabById(subtab.id)?.selectedSection,
        AppSection.containers,
      );
      await controller.selectTab(main.id);
      controller.setTabSection(main.id, AppSection.settings);
      expect(controller.state.activeTab.selectedSection, AppSection.settings);
      expect(
        controller.state.tabById(subtab.id)?.selectedSection,
        AppSection.containers,
      );
      await controller.selectTab(subtab.id);
      expect(controller.state.activeId, main.id);

      final reloaded = SessionController(preferences);
      addTearDown(reloaded.dispose);
      expect(reloaded.state.sessions, hasLength(1));
      expect(reloaded.state.tabs, hasLength(1));
      expect(reloaded.state.activeTabId, main.id);

      await controller.removeTab(subtab.id);
      expect(controller.state.sessions, hasLength(1));
      expect(controller.state.tabs, hasLength(1));
      expect(controller.state.activeTabId, main.id);
    },
  );

  test('falls back to the host label when no custom name is set', () {
    const session = DockyardSession(
      id: 'one',
      settings: DockyardSettings(
        serverUrl: 'http://192.168.1.10:8080/',
        adminToken: '0123456789abcdef',
      ),
    );

    expect(session.displayName, '192.168.1.10:8080');
    expect(session.hostLabel, '192.168.1.10:8080');
    expect(session.copyWith(name: 'NAS').displayName, 'NAS');

    const defaultSession = DockyardSession(
      id: 'default',
      settings: DockyardSettings(
        serverUrl: 'http://192.168.1.10:8080/',
        adminToken: '0123456789abcdef',
      ),
    );
    expect(defaultSession.displayName, 'Dockyard');
  });
}
