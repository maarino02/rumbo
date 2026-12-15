import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/features/locations/data/locations_repository.dart';
import 'package:rumbo/features/locations/domain/live_location.dart';
import 'package:rumbo/features/locations/domain/locations_change.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _eventId = 'eeeeeeee-0000-0000-0000-000000000001';

const _row = <String, dynamic>{
  'id': 'location-1',
  'user_id': 'user-2',
  'lat': 40.4168,
  'lng': -3.7038,
  'accuracy_m': 12.5,
  'travel_mode': 'walking',
  'distance_m': 850,
  'eta_s': 600,
  'updated_at': '2027-01-15T19:00:00+00:00',
  'arrived_at': null,
};

void main() {
  group('locationsChangeFrom', () {
    /// A notice as the SDK builds it from what the server sends.
    PostgresChangePayload notice(
      PostgresChangeEvent event, {
      Map<String, dynamic> newRecord = const {},
      Map<String, dynamic> oldRecord = const {},
    }) => PostgresChangePayload(
      schema: 'public',
      table: 'live_locations',
      commitTimestamp: DateTime.utc(2027),
      eventType: event,
      newRecord: newRecord,
      oldRecord: oldRecord,
      errors: null,
    );

    test('a new or changed row carries the location', () {
      for (final event in [
        PostgresChangeEvent.insert,
        PostgresChangeEvent.update,
      ]) {
        expect(
          LocationsRepository.locationsChangeFrom(
            notice(event, newRecord: {..._row, 'event_id': _eventId}),
          ),
          LocationShared(LiveLocation.fromJson(_row)),
        );
      }
    });

    test('a deleted row carries only its id', () {
      expect(
        LocationsRepository.locationsChangeFrom(
          notice(PostgresChangeEvent.delete, oldRecord: {'id': 'location-1'}),
        ),
        const LocationRemoved('location-1'),
      );
    });

    test('a notice it cannot read means loading again', () {
      for (final payload in [
        notice(PostgresChangeEvent.insert),
        notice(
          PostgresChangeEvent.update,
          newRecord: {..._row, 'travel_mode': 'flying'},
        ),
        notice(PostgresChangeEvent.delete),
      ]) {
        expect(
          LocationsRepository.locationsChangeFrom(payload),
          const LocationsChanged(),
        );
      }
    });
  });
}
