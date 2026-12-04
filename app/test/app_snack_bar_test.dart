import 'package:dockyard/core/theme/app_theme.dart';
import 'package:dockyard/shared/widgets/app_snack_bar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('success snackbar keeps the message readable', (tester) async {
    final theme = AppTheme.light;

    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => AppSnackBar.show(
                ScaffoldMessenger.of(context),
                Theme.of(context),
                kind: AppSnackKind.success,
                message: 'Settings saved',
              ),
              child: const Text('show'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('show'));
    await tester.pumpAndSettle();

    final message = tester.widget<Text>(find.text('Settings saved'));
    expect(message.style?.color, theme.colorScheme.onSurface);
    expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);

    // Let the snackbar timer finish so the test leaves no pending timers.
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
  });

  test('errors use the error accent and stay up longer', () {
    final theme = AppTheme.dark;
    final snackBar = AppSnackBar.build(
      theme,
      kind: AppSnackKind.error,
      message: 'Couldn’t refresh metrics',
    );

    expect(snackBar.duration, const Duration(seconds: 4));
    expect(AppSnackBar.iconFor(AppSnackKind.error), Icons.error_rounded);
    expect(
      AppSnackBar.colorFor(theme, AppSnackKind.error),
      theme.colorScheme.error,
    );
  });

  test('a custom duration overrides the default', () {
    final snackBar = AppSnackBar.build(
      AppTheme.light,
      kind: AppSnackKind.success,
      message: 'Exported logs',
      duration: const Duration(seconds: 6),
    );

    expect(snackBar.duration, const Duration(seconds: 6));
  });
}
