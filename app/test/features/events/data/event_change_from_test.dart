import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/features/events/data/events_repository.dart';
import 'package:rumbo/features/events/domain/event_change.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _eventId = 'eeeeeeee-0000-0000-0000-000000000001';

void main() {
  group('eventChangeFrom', () {
    /// A notice on `events` as the SDK builds it from what the server sends.
    PostgresChangePayload notice(
      PostgresChangeEvent event, {
      Map<String, dynamic> newRecord = const {},
      Map<String, dynamic> oldRecord = const {},
    }) => PostgresChangePayload(
      schema: 'public',
      table: 'events',
      commitTimestamp: DateTime.utc(2027),
      eventType: event,
      newRecord: newRecord,
      oldRecord: oldRecord,
      errors: null,
    );

    test('a changed event means loading it again', () {
      expect(
        EventsRepository.eventChangeFrom(
          notice(
            PostgresChangeEvent.update,
            newRecord: {'id': _eventId, 'title': 'Cena'},
          ),
          _eventId,
        ),
        const EventUpdated(),
      );
    });

    test('a delete of this event says it is gone', () {
      expect(
        EventsRepository.eventChangeFrom(
          notice(PostgresChangeEvent.delete, oldRecord: {'id': _eventId}),
          _eventId,
        ),
        const EventDeleted(),
      );
    });

    test('a delete of another event is not passed on', () {
      // Deletes cannot be filtered: they arrive for every event.
      expect(
        EventsRepository.eventChangeFrom(
          notice(PostgresChangeEvent.delete, oldRecord: {'id': 'another'}),
          _eventId,
        ),
        isNull,
      );
    });

    test('a delete it cannot read means loading the event again', () {
      for (final oldRecord in [
        <String, dynamic>{},
        <String, dynamic>{'id': null},
        <String, dynamic>{'id': 9},
      ]) {
        expect(
          EventsRepository.eventChangeFrom(
            notice(PostgresChangeEvent.delete, oldRecord: oldRecord),
            _eventId,
          ),
          const EventUpdated(),
          reason: '$oldRecord',
        );
      }
    });
  });
}
