import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'core/theme/app_theme.dart';
import 'core/theme/theme_controller.dart';
import 'features/shell/presentation/app_shell.dart';

/// Root widget of the Dockyard client.
///
/// There is no login route: connection details are stored locally and the
/// daemon session is established in the background by the live controller.
class DockyardApp extends ConsumerWidget {
  const DockyardApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appearance = ref.watch(themeControllerProvider);

    return MaterialApp(
      title: 'Dockyard',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.build(
        brightness: Brightness.light,
        background: appearance.background.seed,
        accent: appearance.accent.seed,
        backgroundIntensity: appearance.backgroundIntensity,
        accentIntensity: appearance.accentIntensity,
      ),
      darkTheme: AppTheme.build(
        brightness: Brightness.dark,
        background: appearance.background.seed,
        accent: appearance.accent.seed,
        backgroundIntensity: appearance.backgroundIntensity,
        accentIntensity: appearance.accentIntensity,
      ),
      themeMode: ThemeMode.system,
      scrollBehavior: const _DockyardScrollBehavior(),
      home: const AppShell(),
    );
  }
}

/// Hides the automatic desktop scrollbars across the app. Scroll views still
/// work with the mouse wheel and trackpad; only the indicator is removed.
class _DockyardScrollBehavior extends MaterialScrollBehavior {
  const _DockyardScrollBehavior();

  @override
  Widget buildScrollbar(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) => child;
}
