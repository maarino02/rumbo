import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/features/events/domain/event.dart';
import 'package:rumbo/features/places/domain/place.dart';

const _row = {
  'id': 'event-1',
  'organizer_id': 'user-1',
  'title': 'Cena',
  'description': 'Trae postre',
  'starts_at': '2027-01-15T19:00:00+00:00',
  'ends_at': '2027-01-16T03:00:00+00:00',
  'open_ended': true,
  'place_name': 'Casa de Ana',
  'place_lat': 40.4168,
  'place_lng': -3.7038,
  'invite_code': 'abcdefghijklmnop',
};

/// The row with some columns changed.
Map<String, dynamic> _rowWith(Map<String, Object?> changes) => {
  ..._row,
  ...changes,
};

void main() {
  test('reads when it was cancelled', () {
    expect(Event.fromJson(_row).isCancelled, isFalse);
    final event = Event.fromJson(
      _rowWith({'cancelled_at': '2027-01-14T10:00:00+00:00'}),
    );
    expect(event.isCancelled, isTrue);
    expect(event.cancelledAt, DateTime.utc(2027, 1, 14, 10));
    expect(event, isNot(Event.fromJson(_row)));
  });

  group('can be deleted, as the database allows,', () {
    // It goes from the 15th at 19:00 to the 16th at 3:00.
    final event = Event.fromJson(_row);
    final cancelled = Event.fromJson(
      _rowWith({'cancelled_at': '2027-01-10T10:00:00+00:00'}),
    );
    final before = DateTime.utc(2027, 1, 9);

    test('without other members', () {
      expect(event.canBeDeletedAt(before, hasAttendees: false), isTrue);
      expect(event.canBeDeletedAt(before, hasAttendees: true), isFalse);
    });

    test('once it is over', () {
      final end = DateTime.utc(2027, 1, 16, 3);
      final justBefore = end.subtract(const Duration(seconds: 1));
      expect(event.canBeDeletedAt(justBefore, hasAttendees: true), isFalse);
      expect(event.canBeDeletedAt(end, hasAttendees: true), isTrue);
    });

    test('a day after cancelling it', () {
      final aDayLater = DateTime.utc(2027, 1, 11, 10);
      final justBefore = aDayLater.subtract(const Duration(seconds: 1));
      expect(cancelled.canBeDeletedAt(justBefore, hasAttendees: true), isFalse);
      expect(cancelled.canBeDeletedAt(aDayLater, hasAttendees: true), isTrue);
    });
  });

  test('reads a full row as PostgREST returns it', () {
    expect(
      Event.fromJson(_row),
      Event(
        id: 'event-1',
        organizerId: 'user-1',
        title: 'Cena',
        inviteCode: 'abcdefghijklmnop',
        description: 'Trae postre',
        startsAt: DateTime.utc(2027, 1, 15, 19),
        endsAt: DateTime.utc(2027, 1, 16, 3),
        openEnded: true,
        place: const Place(
          name: 'Casa de Ana',
          latitude: 40.4168,
          longitude: -3.7038,
        ),
      ),
    );
  });

  test('with or without an end time are different events', () {
    expect(
      Event.fromJson(_row),
      isNot(Event.fromJson(_rowWith({'open_ended': false}))),
    );
  });

  test('keeps the dates in UTC', () {
    final event = Event.fromJson(_row);

    expect(event.startsAt!.isUtc, isTrue);
    expect(event.endsAt!.isUtc, isTrue);
  });

  test('reads an event without date, place or description', () {
    final event = Event.fromJson(
      _rowWith({
        'description': null,
        'starts_at': null,
        'ends_at': null,
        'open_ended': false,
        'place_name': null,
        'place_lat': null,
        'place_lng': null,
      }),
    );

    expect(event.description, isNull);
    expect(event.startsAt, isNull);
    expect(event.endsAt, isNull);
    expect(event.place, isNull);
  });

  test('reads whole-number coordinates, which JSON sends as integers', () {
    final event = Event.fromJson(_rowWith({'place_lat': 40, 'place_lng': -3}));

    expect(event.place!.latitude, 40.0);
    expect(event.place!.longitude, -3.0);
  });

  test('reads a place with a name and no coordinates', () {
    final event = Event.fromJson(
      _rowWith({'place_lat': null, 'place_lng': null}),
    );

    expect(event.place, const Place(name: 'Casa de Ana'));
    expect(event.place!.hasCoordinates, isFalse);
  });

  test('fails on a row with an unexpected shape', () {
    expect(
      () => Event.fromJson(_rowWith({'title': 42})),
      throwsA(isA<TypeError>()),
    );
  });

  test('rejects a start without an end in development', () {
    expect(
      () => Event(
        id: 'event-1',
        organizerId: 'user-1',
        title: 'Cena',
        inviteCode: 'abcdefghijklmnop',
        startsAt: DateTime.utc(2027),
      ),
      throwsA(isA<AssertionError>()),
    );
  });
}
