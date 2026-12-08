import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'core/config/debug_options.dart';
import 'core/config/preferences.dart';
import 'core/config/session_controller.dart';

Future<void> main(List<String> arguments) async {
  WidgetsFlutterBinding.ensureInitialized();
  final debugOptions = DebugOptions.parse(arguments);
  final preferences = await FilePreferences.load();

  runApp(
    ProviderScope(
      overrides: [
        preferencesProvider.overrideWithValue(preferences),
        debugOptionsProvider.overrideWithValue(debugOptions),
      ],
      child: const DockyardApp(),
    ),
  );

  if (debugOptions.quitAfterLoad) {
    // Wait until the shell and its base widgets have been rendered once, then
    // close the process. This is useful for smoke-testing startup automation.
    WidgetsBinding.instance.addPostFrameCallback((_) => exit(0));
  }
}
