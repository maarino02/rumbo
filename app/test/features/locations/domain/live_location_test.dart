import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/features/locations/domain/live_location.dart';
import 'package:rumbo/features/locations/domain/travel_mode.dart';
import 'package:rumbo/features/places/domain/place.dart';

const _row = <String, dynamic>{
  'id': 'location-1',
  'user_id': 'user-2',
  'lat': 40.4168,
  'lng': -3.7038,
  'accuracy_m': 12.5,
  'travel_mode': 'cycling',
  'distance_m': 850,
  'eta_s': 190,
  'updated_at': '2027-01-15T19:00:00.123456+00:00',
  'arrived_at': null,
};

/// The location of [_row] with some columns changed.
LiveLocation _read(Map<String, dynamic> changes) =>
    LiveLocation.fromJson({..._row, ...changes});

/// A location [metres] north of [_place], on the sphere of the database.
LiveLocation _north(double metres, {DateTime? arrivedAt}) => LiveLocation(
  id: 'location-1',
  userId: 'user-2',
  latitude: 40 + metres / 111194.93,
  longitude: -3,
  accuracyM: 10,
  travelMode: TravelMode.walking,
  updatedAt: DateTime.utc(2027),
  arrivedAt: arrivedAt,
);

const _place = Place(latitude: 40, longitude: -3);
const _nameOnly = Place(name: 'Casa de Ana');

void main() {
  group('fromJson', () {
    test('reads a row', () {
      expect(
        LiveLocation.fromJson(_row),
        LiveLocation(
          id: 'location-1',
          userId: 'user-2',
          latitude: 40.4168,
          longitude: -3.7038,
          accuracyM: 12.5,
          travelMode: TravelMode.cycling,
          distanceM: 850,
          eta: const Duration(minutes: 3, seconds: 10),
          updatedAt: DateTime.utc(2027, 1, 15, 19, 0, 0, 123, 456),
        ),
      );
    });

    test('reads numbers that arrive as integers', () {
      final location = _read({'lat': 40, 'lng': -3, 'accuracy_m': 12});

      expect(location.latitude, 40.0);
      expect(location.longitude, -3.0);
      expect(location.accuracyM, 12.0);
    });

    test('reads a location without a route', () {
      final location = _read({'distance_m': null, 'eta_s': null});

      expect(location.distanceM, isNull);
      expect(location.eta, isNull);
    });

    test('reads when the attendee arrived', () {
      final location = _read({'arrived_at': '2027-01-15T19:05:00+00:00'});

      expect(location.arrivedAt, DateTime.utc(2027, 1, 15, 19, 5));
    });

    test('rejects what it does not know as a FormatException', () {
      for (final row in [
        {..._row, 'travel_mode': 'flying'},
        {..._row, 'lat': null},
        {..._row, 'updated_at': 'yesterday'},
        {'id': 'location-1'},
      ]) {
        expect(() => LiveLocation.fromJson(row), throwsFormatException);
      }
    });
  });

  group('metresTo', () {
    test('is never less than what the database computes', () {
      // The database uses a radius of 6371 km: 500 m there must not be less
      // here, or the app would offer what the database rejects.
      expect(_north(500).metresTo(_place), inInclusiveRange(500, 501));
    });

    test('is null without coordinates', () {
      expect(_north(0).metresTo(_nameOnly), isNull);
      expect(_north(0).metresTo(null), isNull);
    });
  });

  group('hasArrivedAt', () {
    test('when less than 100 m away', () {
      expect(_north(99).hasArrivedAt(_place), isTrue);
      expect(_north(101).hasArrivedAt(_place), isFalse);
    });

    test('when they said so, at any distance and without a place', () {
      final arrived = _north(400, arrivedAt: DateTime.utc(2027));

      expect(arrived.hasArrivedAt(_place), isTrue);
      expect(arrived.hasArrivedAt(null), isTrue);
    });

    test('not when the place is unknown', () {
      expect(_north(0).hasArrivedAt(_nameOnly), isFalse);
      expect(_north(0).hasArrivedAt(null), isFalse);
    });
  });

  group('canMarkArrivalAt', () {
    test('up to 500 m away, also next to the place', () {
      expect(_north(10).canMarkArrivalAt(_place), isTrue);
      expect(_north(499).canMarkArrivalAt(_place), isTrue);
      expect(_north(501).canMarkArrivalAt(_place), isFalse);
    });

    test('not twice', () {
      expect(
        _north(10, arrivedAt: DateTime.utc(2027)).canMarkArrivalAt(_place),
        isFalse,
      );
    });

    test('not when the place is unknown', () {
      expect(_north(0).canMarkArrivalAt(_nameOnly), isFalse);
      expect(_north(0).canMarkArrivalAt(null), isFalse);
    });
  });

  test('its text does not say where the attendee is', () {
    final text = LiveLocation.fromJson(_row).toString();

    expect(text, isNot(contains('40.4')));
    expect(text, isNot(contains('3.7')));
  });
}
