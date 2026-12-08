import 'package:dockyard/shared/widgets/sparkline.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('shows the nearest timestamp and value on hover', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 240,
              child: Sparkline(
                values: [10, 25, 50],
                timestamps: [
                  DateTime(2026, 1, 2, 9, 5, 3),
                  DateTime(2026, 1, 2, 9, 6, 3),
                  DateTime(2026, 1, 2, 9, 7, 3),
                ],
                formatValue: (value) => '${value.toStringAsFixed(0)}%',
                color: Colors.blue,
              ),
            ),
          ),
        ),
      ),
    );

    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: Offset.zero);
    await gesture.moveTo(tester.getCenter(find.byType(Sparkline)));
    await tester.pump();

    expect(find.text('2026-01-02 09:06:03'), findsOneWidget);
    expect(find.text('25%'), findsOneWidget);

    final bounds = tester.getRect(find.byType(Sparkline));
    await gesture.moveTo(Offset(bounds.right - 12, bounds.center.dy));
    await tester.pump();
    expect(find.text('2026-01-02 09:07:03'), findsOneWidget);
    expect(find.text('50%'), findsOneWidget);

    await gesture.moveTo(Offset(bounds.left + 12, bounds.center.dy));
    await tester.pump();
    expect(find.text('2026-01-02 09:05:03'), findsOneWidget);
    expect(find.text('10%'), findsOneWidget);
    await gesture.removePointer();
  });
}
