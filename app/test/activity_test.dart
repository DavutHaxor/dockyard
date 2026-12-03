import 'package:dockyard/core/models/activity.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parses supported container lifecycle events', () {
    final event = ActivityEvent.fromContainerJson({
      'timestamp': '2026-12-03T12:00:00Z',
      'action': 'die',
      'container_id': 'abc123',
      'container_name': 'web',
    });

    expect(event, isNotNull);
    expect(event!.kind, ActivityEventKind.containerDied);
    expect(event.detail, 'web');
    expect(event.timestamp, DateTime.utc(2026, 12, 3, 12));
  });

  test('ignores unknown or malformed container events', () {
    expect(
      ActivityEvent.fromContainerJson({
        'timestamp': '2026-12-03T12:00:00Z',
        'action': 'create',
      }),
      isNull,
    );
    expect(
      ActivityEvent.fromContainerJson({
        'timestamp': 'not a timestamp',
        'action': 'start',
      }),
      isNull,
    );
  });
}
