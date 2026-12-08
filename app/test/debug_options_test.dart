import 'package:dockyard/core/config/debug_options.dart';
import 'package:dockyard/core/config/preferences.dart';
import 'package:dockyard/core/config/session_controller.dart';
import 'package:dockyard/core/state/live_controller.dart';
import 'package:dockyard/core/state/live_state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parses comma-separated debug options', () {
    final none = DebugOptions.parse([]);
    expect(none.fakeApi, isFalse);
    expect(none.quitAfterLoad, isFalse);
    expect(DebugOptions.parse(['--debug=fake_api']).fakeApi, isTrue);
    expect(DebugOptions.parse(['--debug=,fake_api,']).fakeApi, isTrue);
    expect(DebugOptions.parse(['--other=value']).fakeApi, isFalse);
    expect(
      DebugOptions.parse(['--debug=quit_after_load']).quitAfterLoad,
      isTrue,
    );
    final both = DebugOptions.parse(['--debug=fake_api,quit_after_load']);
    expect(both.fakeApi, isTrue);
    expect(both.quitAfterLoad, isTrue);
    expect(
      () => DebugOptions.parse(['--debug=unknown']),
      throwsFormatException,
    );
  });

  test(
    'fake API provides fixed local metrics, containers, and processes',
    () async {
      final container = ProviderContainer(
        overrides: [
          preferencesProvider.overrideWithValue(MemoryPreferences()),
          debugOptionsProvider.overrideWithValue(
            const DebugOptions(fakeApi: true),
          ),
        ],
      );
      addTearDown(container.dispose);

      final state = container.read(liveControllerProvider('default'));

      expect(state.status, LiveStatus.live);
      expect(state.configured, isTrue);
      expect(state.containers, hasLength(6));
      expect(state.processes, isNotEmpty);
      expect(state.history, hasLength(60));
      expect(state.latest?.cpuPercent, 27);
      final controller = container.read(
        liveControllerProvider('default').notifier,
      );
      await controller.refresh();
      expect(
        identical(state, container.read(liveControllerProvider('default'))),
        isTrue,
      );
    },
  );
}
