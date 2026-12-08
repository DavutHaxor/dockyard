import 'package:dockyard/app.dart';
import 'package:dockyard/core/config/preferences.dart';
import 'package:dockyard/core/config/session_controller.dart';
import 'package:dockyard/core/config/settings.dart';
import 'package:dockyard/core/models/host_process.dart';
import 'package:dockyard/core/network/api_client.dart';
import 'package:dockyard/core/state/live_controller.dart';
import 'package:dockyard/core/state/live_state.dart';
import 'package:dockyard/features/shell/presentation/session_tabs.dart';
import 'package:dockyard/features/processes/presentation/processes_page.dart';
import 'package:dockyard/shared/widgets/page_scaffold.dart';
import 'package:dockyard/shared/widgets/status_pill.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Map<String, Object?> _sessionsConfig(List<String> names) => {
  ConfigKeys.activeSession: 'session-0',
  ConfigKeys.sessions: [
    for (var index = 0; index < names.length; index++)
      {
        'id': 'session-$index',
        'name': names[index],
        'server_url': 'http://session$index.test:8080',
        'admin_token': '',
      },
  ],
};

Future<MemoryPreferences> _pumpApp(
  WidgetTester tester, {
  Map<String, Object?> preferences = const {},
}) async {
  final prefs = MemoryPreferences(preferences);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [preferencesProvider.overrideWithValue(prefs)],
      child: const DockyardApp(),
    ),
  );
  await tester.pump();
  return prefs;
}

Finder _railLabel(String label) {
  final rail = find.byType(NavigationRail);
  final tooltip = find.descendant(of: rail, matching: find.byTooltip(label));
  if (tooltip.evaluate().isNotEmpty) return tooltip;
  return find.descendant(of: rail, matching: find.text(label));
}

Finder _topTabCloseButtons() => find.descendant(
  of: find.byType(SessionTabs),
  matching: find.byIcon(Icons.close_rounded),
);

Finder _newSessionButton() => find.descendant(
  of: find.byType(SessionTabs),
  matching: find.byIcon(Icons.add_rounded),
);

void main() {
  testWidgets('compact live status pill displays its label', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Center(
          child: SizedBox(
            width: 56,
            child: StatusPill(status: LiveStatus.live, compact: true),
          ),
        ),
      ),
    );

    expect(find.text('Live'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('renders a vertical rail with all sections', (tester) async {
    await _pumpApp(tester);

    final rail = tester.widget<NavigationRail>(find.byType(NavigationRail));
    expect(rail.selectedIndex, 0);
    expect(rail.destinations, hasLength(7));
    expect(_railLabel('Overview'), findsOneWidget);
    expect(_railLabel('Containers'), findsOneWidget);
    expect(_railLabel('Logs'), findsOneWidget);
    expect(_railLabel('Processes'), findsOneWidget);
    expect(_railLabel('Metrics'), findsOneWidget);
    expect(_railLabel('Events'), findsOneWidget);
    expect(_railLabel('Alerts'), findsNothing);
    expect(_railLabel('Settings'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(NavigationRail),
        matching: find.text('Dockyard'),
      ),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.sailing_rounded), findsNothing);

    // No login screen: the first run asks for connection details instead.
    expect(find.text('Connect your daemon'), findsOneWidget);
    expect(find.text('Open settings'), findsOneWidget);
  });

  testWidgets(
    'navigation entry hover highlight updates instantly over icon or label',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await _pumpApp(tester);

      final highlight = find.byKey(
        ValueKey(
          'navigation-highlight-${Icons.inventory_2_outlined.codePoint}',
        ),
      );
      final box = tester.widget<DecoratedBox>(highlight);
      expect((box.decoration as BoxDecoration).color, Colors.transparent);

      final pointer = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await pointer.addPointer(location: tester.getCenter(highlight));
      await pointer.moveTo(tester.getCenter(highlight));
      await tester.pump();

      final hovered = tester.widget<DecoratedBox>(highlight);
      expect(
        (hovered.decoration as BoxDecoration).color,
        isNot(Colors.transparent),
      );

      final label = find.descendant(
        of: find.byType(NavigationRail),
        matching: find.text('Containers'),
      );
      await pointer.moveTo(tester.getCenter(label));
      await tester.pump();
      final hoveredLabel = tester.widget<DecoratedBox>(highlight);
      expect(
        (hoveredLabel.decoration as BoxDecoration).color,
        isNot(Colors.transparent),
      );
      await pointer.removePointer();
    },
  );

  testWidgets('middle-click navigation opens a closable section tab', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(800, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _pumpApp(tester);

    final metrics = _railLabel('Metrics');
    final position = tester.getCenter(metrics);
    final pointer = await tester.createGesture(
      kind: PointerDeviceKind.mouse,
      buttons: kMiddleMouseButton,
    );
    await pointer.down(position);
    await pointer.up();
    await tester.pumpAndSettle();

    final metricsTab = find.descendant(
      of: find.byType(SessionTabs),
      matching: find.text('Dockyard/Metrics'),
    );
    expect(metricsTab, findsOneWidget);

    await tester.tap(_railLabel('Containers'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(SessionTabs),
        matching: find.text('Dockyard/Containers'),
      ),
      findsOneWidget,
    );

    await tester.tap(_topTabCloseButtons());
    await tester.pumpAndSettle();

    expect(metricsTab, findsNothing);
    expect(find.byType(AlertDialog), findsNothing);
    expect(tester.widgetList(find.byType(NavigationRail)), hasLength(1));
    expect(
      tester.widget<NavigationRail>(find.byType(NavigationRail)).selectedIndex,
      0,
    );
  });

  testWidgets('holding and dragging a tab changes its order', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _pumpApp(
      tester,
      preferences: _sessionsConfig(['Alpha', 'Beta', 'Gamma']),
    );

    Finder tabFinder(String name) => find.descendant(
      of: find.byType(SessionTabs),
      matching: find.text(name),
    );
    final start = tester.getCenter(tabFinder('Alpha'));
    final end = tester.getCenter(_newSessionButton());
    final pointer = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await pointer.down(start);
    await pointer.moveTo(end);
    await tester.pumpAndSettle();
    final dragPreview = find.byKey(const ValueKey('drag-preview-session-0'));
    expect(dragPreview, findsOneWidget);
    expect(tester.widget<Opacity>(dragPreview).opacity, lessThan(1));
    await pointer.up();
    await tester.pumpAndSettle();

    expect(
      tester.getTopLeft(tabFinder('Beta')).dx,
      lessThan(tester.getTopLeft(tabFinder('Alpha')).dx),
    );
    expect(
      tester.getTopLeft(tabFinder('Gamma')).dx,
      lessThan(tester.getTopLeft(tabFinder('Alpha')).dx),
    );
    expect(
      tester.getRect(_newSessionButton()).left,
      greaterThan(tester.getRect(tabFinder('Alpha')).right),
    );
  });

  testWidgets('switches sections from the rail', (tester) async {
    await _pumpApp(tester);

    await tester.tap(_railLabel('Settings'));
    await tester.pumpAndSettle();

    expect(
      tester.widget<NavigationRail>(find.byType(NavigationRail)).selectedIndex,
      6,
    );
    expect(find.text('Daemon connection'), findsOneWidget);
    expect(find.text('Server URL'), findsOneWidget);
    expect(find.text('Admin token'), findsOneWidget);
    expect(find.text('Alert thresholds'), findsOneWidget);
    expect(find.text('Warning at'), findsOneWidget);
    expect(find.text('Critical at'), findsOneWidget);
    expect(
      find.text(
        'Dockyard exchanges the admin token for a short-lived session in the '
        'background. No login screen is involved.',
      ),
      findsNothing,
    );
    expect(
      find.text(
        'When off, the daemon address is hidden on overview, metrics, and '
        'session tabs.',
      ),
      findsNothing,
    );
    expect(
      find.text('Shown on the session tab. Defaults to the daemon host name.'),
      findsNothing,
    );
    expect(
      find.text(
        'Percentages apply to CPU, memory, and disk. The warning threshold '
        'must stay below the critical threshold.',
      ),
      findsNothing,
    );
    expect(
      find.text(
        'Updates arrive over a WebSocket and reconnect automatically when '
        'the daemon restarts.',
      ),
      findsNothing,
    );

    await tester.tap(_railLabel('Containers'));
    await tester.pumpAndSettle();

    expect(
      tester.widget<NavigationRail>(find.byType(NavigationRail)).selectedIndex,
      1,
    );
    expect(find.text('No daemon configured'), findsOneWidget);
  });

  testWidgets('opens the Processes menu', (tester) async {
    await _pumpApp(tester);

    await tester.tap(_railLabel('Processes'));
    await tester.pumpAndSettle();

    expect(
      tester.widget<NavigationRail>(find.byType(NavigationRail)).selectedIndex,
      3,
    );
    expect(find.text('No daemon configured'), findsOneWidget);
    expect(
      find.text(
        'Connect to your daemon to view processes running on the host.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('shows host process details in the process table', (
    tester,
  ) async {
    const sessionId = 'process-session';
    final settings = DockyardSettings(
      serverUrl: 'http://daemon.test:8080',
      adminToken: '0123456789abcdef',
    );
    final preferences = MemoryPreferences({
      ConfigKeys.activeSession: sessionId,
      ConfigKeys.sessions: [
        {
          'id': sessionId,
          'name': '',
          'server_url': settings.serverUrl,
          'admin_token': settings.adminToken,
        },
      ],
    });
    final api = ApiClient(settings: settings);
    addTearDown(api.close);
    final controller = LiveController(api, settings)
      ..state = const LiveState(
        configured: true,
        status: LiveStatus.live,
        processes: [
          HostProcess(
            pid: 42,
            user: 'dockyard',
            command: 'worker --serve',
            runtimeSeconds: 123.5,
            cpuPercent: 17.25,
            memoryBytes: 1048576,
            memoryPercent: 0.1,
          ),
          HostProcess(
            pid: 43,
            user: 'daemon',
            command: 'idle-worker',
            runtimeSeconds: 300,
            cpuPercent: 3,
            memoryBytes: 2097152,
            memoryPercent: 0.2,
          ),
        ],
      );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          preferencesProvider.overrideWithValue(preferences),
          sessionControllerProvider.overrideWith(
            (ref) => SessionController(ref.watch(preferencesProvider)),
          ),
          activeSessionIdProvider.overrideWithValue(sessionId),
          activeSettingsProvider.overrideWithValue(settings),
          liveControllerProvider(sessionId).overrideWith((ref) => controller),
        ],
        child: const MaterialApp(home: Scaffold(body: ProcessesPage())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('42'), findsOneWidget);
    expect(find.text('dockyard'), findsOneWidget);
    expect(find.text('worker --serve'), findsOneWidget);
    expect(find.text('2m'), findsOneWidget);
    expect(find.text('17%'), findsOneWidget);
    expect(find.text('1.0 MB'), findsOneWidget);
    expect(find.text('0.1%'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('worker --serve')).dy,
      lessThan(tester.getTopLeft(find.text('idle-worker')).dy),
    );

    await tester.tap(find.text('CPU'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.arrow_upward_rounded), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('idle-worker')).dy,
      lessThan(tester.getTopLeft(find.text('worker --serve')).dy),
    );

    await tester.tap(find.text('MEMORY'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.arrow_downward_rounded), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('idle-worker')).dy,
      lessThan(tester.getTopLeft(find.text('worker --serve')).dy),
    );

    await tester.tap(find.text('MEMORY'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.arrow_upward_rounded), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('worker --serve')).dy,
      lessThan(tester.getTopLeft(find.text('idle-worker')).dy),
    );

    final storedSessions = preferences.read(ConfigKeys.sessions) as List;
    final storedSession = Map<String, Object?>.from(
      storedSessions.single as Map,
    );
    expect(storedSession['process_sort'], 'memory');
    expect(storedSession['process_sort_ascending'], isTrue);
  });

  testWidgets('scrolls Settings over blank horizontal space', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1600, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _pumpApp(tester);
    await tester.tap(_railLabel('Settings'));
    await tester.pumpAndSettle();

    final scrollView = find
        .descendant(
          of: find.byType(PageScaffold).last,
          matching: find.byType(SingleChildScrollView),
        )
        .first;
    final rect = tester.getRect(scrollView);
    final scrollableFinder = find
        .descendant(of: scrollView, matching: find.byType(Scrollable))
        .first;
    final scrollable = tester.state<ScrollableState>(scrollableFinder);
    final before = scrollable.position.pixels;
    const blankSidePosition = Offset(1590, 450);
    expect(rect.right, lessThan(blankSidePosition.dx));

    await tester.sendEventToBinding(
      PointerScrollEvent(
        position: blankSidePosition,
        scrollDelta: const Offset(0, 180),
      ),
    );
    await tester.pumpAndSettle();

    expect(scrollable.position.pixels, greaterThan(before));

    await tester.tap(_railLabel('Overview'));
    await tester.pumpAndSettle();

    final overviewScrollView = find
        .descendant(
          of: find.byType(PageScaffold).last,
          matching: find.byType(SingleChildScrollView),
        )
        .first;
    final overviewScrollableFinder = find
        .descendant(of: overviewScrollView, matching: find.byType(Scrollable))
        .first;
    final overviewScrollable = tester.state<ScrollableState>(
      overviewScrollableFinder,
    );
    final overviewBefore = overviewScrollable.position.pixels;

    await tester.sendEventToBinding(
      const PointerScrollEvent(
        position: blankSidePosition,
        scrollDelta: Offset(0, 180),
      ),
    );
    await tester.pumpAndSettle();

    expect(overviewScrollable.position.pixels, overviewBefore);
  });

  testWidgets('persists server URL and token visibility', (tester) async {
    final preferences = await _pumpApp(tester);
    await tester.tap(_railLabel('Settings'));
    await tester.pumpAndSettle();

    expect(find.byTooltip('Hide server URL'), findsOneWidget);
    expect(find.byTooltip('Show token'), findsOneWidget);

    await tester.tap(find.byTooltip('Hide server URL'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Show token'));
    await tester.pumpAndSettle();

    expect(find.byTooltip('Show server URL'), findsOneWidget);
    expect(find.byTooltip('Hide token'), findsOneWidget);
    expect(preferences.read(ConfigKeys.visibility), {
      'serverUrl': false,
      'adminToken': true,
    });
  });

  testWidgets('restores persisted server URL and token visibility', (
    tester,
  ) async {
    await _pumpApp(
      tester,
      preferences: {
        ConfigKeys.visibility: {'serverUrl': false, 'adminToken': true},
      },
    );
    await tester.tap(_railLabel('Settings'));
    await tester.pumpAndSettle();

    expect(find.byTooltip('Show server URL'), findsOneWidget);
    expect(find.byTooltip('Hide token'), findsOneWidget);
  });

  testWidgets('persists sorted-stat accent preference', (tester) async {
    final preferences = await _pumpApp(tester);
    await tester.tap(_railLabel('Settings'));
    await tester.pumpAndSettle();

    final accentSwitch = find.byKey(
      const ValueKey('display-accent-on-sorted-stats'),
    );
    await tester.ensureVisible(accentSwitch);
    await tester.tap(accentSwitch);
    await tester.pumpAndSettle();

    final sessions = preferences.read(ConfigKeys.sessions) as List;
    final session = Map<String, Object?>.from(sessions.single as Map);
    expect(session['display_accent_color_on_sorted_stats'], isTrue);
    expect(session['process_sort'], 'cpu');
    expect(session['process_sort_ascending'], isFalse);
  });

  testWidgets('add session dialog uses persisted token visibility', (
    tester,
  ) async {
    await _pumpApp(
      tester,
      preferences: {
        ConfigKeys.visibility: {'adminToken': true},
      },
    );
    await tester.tap(_newSessionButton());
    await tester.pumpAndSettle();

    expect(find.byTooltip('Hide token'), findsOneWidget);
  });

  testWidgets('shows background and accent swatches in settings', (
    tester,
  ) async {
    await _pumpApp(tester);
    await tester.tap(_railLabel('Settings'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Appearance'));
    await tester.pumpAndSettle();

    expect(find.text('Appearance'), findsOneWidget);
    expect(find.text('App'), findsOneWidget);
    expect(find.text('Accent'), findsOneWidget);
    expect(find.byType(Slider), findsNWidgets(4));
    expect(
      find.byKey(const ValueKey('background-intensity-slider')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('accent-intensity-slider')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('background-blue')), findsOneWidget);
    expect(find.byKey(const ValueKey('accent-blue')), findsOneWidget);
    expect(find.byKey(const ValueKey('accent-red')), findsOneWidget);
    expect(find.byKey(const ValueKey('accent-cyan')), findsOneWidget);
    expect(find.byKey(const ValueKey('accent-black')), findsOneWidget);
  });

  testWidgets('changing a swatch updates the app theme', (tester) async {
    await _pumpApp(tester);
    await tester.tap(_railLabel('Settings'));
    await tester.pumpAndSettle();

    final appearance = find.text('Appearance');
    final red = find.byKey(const ValueKey('accent-red'));
    await tester.ensureVisible(appearance);
    await tester.pumpAndSettle();
    await tester.ensureVisible(red);
    await tester.pumpAndSettle();
    final before = Theme.of(tester.element(appearance)).colorScheme.primary;

    await tester.tap(red);
    await tester.pumpAndSettle();

    final after = Theme.of(tester.element(appearance)).colorScheme.primary;
    expect(after, isNot(before));
  });

  testWidgets('alerts when matching black or white app and accent colors', (
    tester,
  ) async {
    await _pumpApp(tester);
    await tester.tap(_railLabel('Settings'));
    await tester.pumpAndSettle();

    final backgroundBlack = find.byKey(const ValueKey('background-black'));
    await tester.ensureVisible(backgroundBlack);
    await tester.tap(backgroundBlack);
    await tester.pumpAndSettle();

    final accentBlack = find.byKey(const ValueKey('accent-black'));
    await tester.ensureVisible(accentBlack);
    await tester.tap(accentBlack);
    await tester.pumpAndSettle();
    expect(find.text('Color combination not allowed'), findsOneWidget);
    expect(
      find.text(
        'Black cannot be used for both App and Accent colors. '
        'Choose a different color for one of them.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    final backgroundWhite = find.byKey(const ValueKey('background-white'));
    await tester.ensureVisible(backgroundWhite);
    await tester.tap(backgroundWhite);
    await tester.pumpAndSettle();

    final accentWhite = find.byKey(const ValueKey('accent-white'));
    await tester.ensureVisible(accentWhite);
    await tester.tap(accentWhite);
    await tester.pumpAndSettle();
    expect(find.text('Color combination not allowed'), findsOneWidget);
  });

  testWidgets('white app slider displays the remapped 0-to-100 range', (
    tester,
  ) async {
    await _pumpApp(tester);
    await tester.tap(_railLabel('Settings'));
    await tester.pumpAndSettle();

    final backgroundWhite = find.byKey(const ValueKey('background-white'));
    await tester.ensureVisible(backgroundWhite);
    await tester.tap(backgroundWhite);
    await tester.pumpAndSettle();

    final appSlider = tester.widget<Slider>(
      find.byKey(const ValueKey('background-intensity-slider')),
    );
    expect(appSlider.min, 0);
    expect(appSlider.max, 1);
    expect(appSlider.value, 0);
    expect(appSlider.divisions, 5);
  });

  testWidgets('auto-saves connection changes after a pause', (tester) async {
    await _pumpApp(tester);
    await tester.tap(_railLabel('Settings'));
    await tester.pumpAndSettle();

    final container = ProviderScope.containerOf(
      tester.element(find.text('Server URL')),
      listen: false,
    );

    await tester.enterText(
      find.byType(TextFormField).first,
      'http://192.168.1.50:8080',
    );
    await tester.enterText(
      find.byType(TextFormField).at(1),
      '0123456789abcdef',
    );

    // The debounce keeps the stored connection untouched while typing.
    await tester.pump(const Duration(milliseconds: 600));
    expect(
      container.read(sessionSettingsProvider('default')).serverUrl,
      isNot('http://192.168.1.50:8080'),
    );

    await tester.pump(const Duration(milliseconds: 800));
    await tester.pumpAndSettle();

    final settings = container.read(sessionSettingsProvider('default'));
    expect(settings.serverUrl, 'http://192.168.1.50:8080');
    expect(settings.adminToken, '0123456789abcdef');
  });

  testWidgets('does not save an invalid connection change', (tester) async {
    await _pumpApp(tester);
    await tester.tap(_railLabel('Settings'));
    await tester.pumpAndSettle();

    final container = ProviderScope.containerOf(
      tester.element(find.text('Server URL')),
      listen: false,
    );
    final original = container
        .read(sessionSettingsProvider('default'))
        .serverUrl;

    await tester.enterText(find.byType(TextFormField).first, 'not-a-url');
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();

    expect(
      container.read(sessionSettingsProvider('default')).serverUrl,
      original,
    );
  });

  testWidgets('validates the connection form when testing', (tester) async {
    await _pumpApp(tester);
    await tester.tap(_railLabel('Settings'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Test connection'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Test connection'));
    await tester.pumpAndSettle();
    expect(find.text('Admin token is required.'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField).first, 'not-a-url');
    await tester.ensureVisible(find.text('Test connection'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Test connection'));
    await tester.pumpAndSettle();
    expect(
      find.text('Use a full URL, for example https://dockyard.example.com'),
      findsOneWidget,
    );
  });

  testWidgets('auto-saves alert threshold sliders with a 5% gap', (
    tester,
  ) async {
    await _pumpApp(tester);
    await tester.tap(_railLabel('Settings'));
    await tester.pumpAndSettle();

    final warningFinder = find.byKey(
      const ValueKey('warning-threshold-slider'),
    );
    final criticalFinder = find.byKey(
      const ValueKey('critical-threshold-slider'),
    );
    await tester.ensureVisible(warningFinder);
    await tester.pumpAndSettle();

    final container = ProviderScope.containerOf(
      tester.element(warningFinder),
      listen: false,
    );
    DockyardSettings settings() =>
        container.read(sessionSettingsProvider('default'));
    expect(settings().warningThreshold, 75);
    expect(settings().criticalThreshold, 90);

    Slider sliderFor(Finder finder) => tester.widget<Slider>(
      find.descendant(of: finder, matching: find.byType(Slider)),
    );

    void releaseSlider(Finder finder, double value) {
      final slider = sliderFor(finder);
      slider.onChangeStart!(slider.value);
      slider.onChanged!(value);
      slider.onChangeEnd!(value);
    }

    releaseSlider(warningFinder, 82);
    await tester.pump(const Duration(milliseconds: 299));
    expect(settings().warningThreshold, 75);
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pumpAndSettle();
    expect(settings().warningThreshold, 80);

    // Warning cannot get closer than 5% to critical.
    releaseSlider(warningFinder, 90);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(settings().warningThreshold, 85);

    // Critical cannot get closer than 5% to warning.
    releaseSlider(criticalFinder, 85);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(settings().criticalThreshold, 90);

    releaseSlider(criticalFinder, 100);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(settings().criticalThreshold, 100);
    expect(settings().warningThreshold, 85);

    final warningInput = find.byKey(
      const ValueKey('Warning at-threshold-input'),
    );
    await tester.enterText(warningInput, '99');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(settings().warningThreshold, 95);

    await tester.enterText(warningInput, '90');
    await tester.pump(const Duration(milliseconds: 1199));
    expect(settings().warningThreshold, 95);
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pumpAndSettle();
    expect(settings().warningThreshold, 90);

    final warningInputSize = tester.getSize(warningInput);
    final warningLayoutSize = tester.getSize(
      find.ancestor(of: warningInput, matching: find.byType(IntrinsicHeight)),
    );
    expect(warningInputSize.height, warningLayoutSize.height);
  });

  testWidgets('shows a setup prompt on metrics and containers too', (
    tester,
  ) async {
    await _pumpApp(tester);

    await tester.tap(_railLabel('Metrics'));
    await tester.pumpAndSettle();
    expect(find.text('No metrics yet'), findsOneWidget);

    await tester.tap(_railLabel('Containers'));
    await tester.pumpAndSettle();
    expect(find.text('No daemon configured'), findsOneWidget);

    await tester.tap(_railLabel('Logs'));
    await tester.pumpAndSettle();
    expect(find.text('No daemon configured'), findsOneWidget);
  });

  testWidgets('switches sessions with ctrl+number and ctrl+tab', (
    tester,
  ) async {
    await _pumpApp(tester, preferences: _sessionsConfig(['Alpha', 'Beta']));

    expect(find.text('Alpha'), findsOneWidget);
    expect(find.text('Beta'), findsOneWidget);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();

    await tester.tap(_railLabel('Settings'));
    await tester.pumpAndSettle();
    expect(find.textContaining('http://session1.test:8080'), findsWidgets);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();

    await tester.tap(_railLabel('Settings'));
    await tester.pumpAndSettle();
    expect(find.textContaining('http://session0.test:8080'), findsWidgets);
  });

  testWidgets('adds an empty session when the form is blank', (tester) async {
    await _pumpApp(tester);

    await tester.tap(_newSessionButton());
    await tester.pumpAndSettle();
    expect(find.text('Add session'), findsWidgets);

    await tester.tap(find.widgetWithText(FilledButton, 'Add session'));
    await tester.pumpAndSettle();

    expect(find.text('Add session'), findsNothing);
    expect(_topTabCloseButtons(), findsNWidgets(2));

    await tester.tap(_topTabCloseButtons().last);
    await tester.pumpAndSettle();

    expect(find.text('Close session?'), findsNothing);
    expect(_topTabCloseButtons(), findsNothing);
  });

  testWidgets('validates the other field when a session is partly filled', (
    tester,
  ) async {
    await _pumpApp(tester);

    await tester.tap(_newSessionButton());
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byType(TextFormField).at(1),
      '0123456789abcdef',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Add session'));
    await tester.pumpAndSettle();
    expect(find.text('Server URL is required.'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Add session'), findsNothing);
  });

  testWidgets('closes a session tab', (tester) async {
    await _pumpApp(tester, preferences: _sessionsConfig(['Alpha', 'Beta']));

    expect(find.text('Alpha'), findsOneWidget);
    expect(find.text('Beta'), findsOneWidget);

    await tester.tap(_topTabCloseButtons().first);
    await tester.pumpAndSettle();

    expect(find.text('Close session?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Alpha'), findsOneWidget);
    expect(find.text('Beta'), findsOneWidget);

    await tester.tap(_topTabCloseButtons().first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Close session'));
    await tester.pumpAndSettle();

    expect(find.text('Alpha'), findsNothing);
    expect(find.text('Beta'), findsOneWidget);
  });

  testWidgets('confirms closing a session with a token but no server URL', (
    tester,
  ) async {
    final preferences = _sessionsConfig(['Alpha', 'Beta']);
    final sessions =
        preferences[ConfigKeys.sessions] as List<Map<String, Object?>>;
    sessions.first['server_url'] = '';
    sessions.first['admin_token'] = '0123456789abcdef';
    await _pumpApp(tester, preferences: preferences);

    await tester.tap(_topTabCloseButtons().first);
    await tester.pumpAndSettle();

    expect(find.text('Close session?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Alpha'), findsOneWidget);
    expect(find.text('Beta'), findsOneWidget);
  });

  testWidgets('shows a scrollbar when session tabs overflow', (tester) async {
    await _pumpApp(
      tester,
      preferences: _sessionsConfig([
        for (var index = 1; index <= 20; index++) 'Session $index',
      ]),
    );
    await tester.pumpAndSettle();

    final scrollbar = tester.widget<Scrollbar>(find.byType(Scrollbar).first);
    expect(scrollbar.thumbVisibility, isTrue);
  });

  testWidgets('vertically centers session tabs in the tab strip', (
    tester,
  ) async {
    await _pumpApp(tester, preferences: _sessionsConfig(['Alpha']));

    final strip = tester.getRect(find.byType(SessionTabs));
    final tab = tester.getRect(
      find
          .ancestor(
            of: find.text('Alpha'),
            matching: find.byType(AnimatedContainer),
          )
          .first,
    );

    expect(tab.height, 40);
    expect(tab.center.dy, closeTo(strip.center.dy, 0.5));
  });

  testWidgets('sizes each session tab to the navigation rail width', (
    tester,
  ) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(1600, 900);
    addTearDown(() {
      tester.view
        ..resetPhysicalSize()
        ..resetDevicePixelRatio();
    });
    await _pumpApp(tester, preferences: _sessionsConfig(['Alpha']));

    Finder tabContainer() => find
        .ancestor(
          of: find.text('Alpha'),
          matching: find.byType(AnimatedContainer),
        )
        .first;

    expect(tester.getSize(tabContainer()).width, 216);

    tester.view.physicalSize = const Size(800, 900);
    await tester.pumpAndSettle();

    expect(tester.getSize(tabContainer()).width, 64);
  });
}
