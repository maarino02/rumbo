import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:rumbo/features/locations/domain/live_location.dart';
import 'package:rumbo/features/locations/domain/travel_mode.dart';
import 'package:rumbo/features/locations/domain/traveller.dart';
import 'package:rumbo/features/locations/presentation/location_texts.dart';
import 'package:rumbo/features/places/domain/place.dart';

import '../../../helpers/fake_events_repository.dart';
import '../../../helpers/fake_locations_repository.dart';

/// 2 km north of the position of [testLocation].
const _place = Place(latitude: 40.4348, longitude: -3.7038);

void main() {
  setUpAll(() => initializeDateFormatting('es'));

  group('arrivalText', () {
    // Local, so the test does not depend on the time zone.
    final shared = DateTime(2027, 1, 15, 20);

    String text(
      LiveLocation location, {
      Place? place = _place,
      int after = 0,
    }) => arrivalText(location, place, shared.add(Duration(minutes: after)));

    test('the time of arrival and the distance by route', () {
      expect(
        text(testLocation(updatedAt: shared)),
        'Llega a las 20:10 · 850 m',
      );
    });

    test('the time of arrival stays the same as time passes', () {
      expect(
        text(testLocation(updatedAt: shared), after: 2),
        'Llega a las 20:10 · 850 m',
      );
      expect(
        text(testLocation(updatedAt: shared), after: 5),
        'Llega a las 20:10 · 850 m · hace 5 min',
      );
      expect(
        text(testLocation(updatedAt: shared), after: 130),
        'Llega a las 20:10 · 850 m · hace 2 h',
      );
    });

    test('without a route, the distance in a straight line', () {
      final location = testLocation(updatedAt: shared, eta: null);

      expect(text(location), 'A 2,0 km en línea recta');
      expect(text(location, place: null), 'De camino');
    });

    test('an approximate location says so', () {
      expect(
        text(testLocation(updatedAt: shared, accuracyM: 2000)),
        'Llega a las 20:10 · 850 m · ubicación aproximada',
      );
    });

    test('only that they have arrived, however long ago', () {
      expect(
        text(testLocation(updatedAt: shared, arrivedAt: shared), after: 30),
        'Ha llegado',
      );
    });
  });

  test('tripText', () {
    final shared = DateTime(2027, 1, 15, 20);
    String text(LiveLocation location, [Place? place = _place]) =>
        tripText(location, place, TravelMode.driving);

    expect(
      text(testLocation(updatedAt: shared)),
      'Llegas a las 20:10 · 850 m · En coche',
    );
    final withoutRoute = testLocation(updatedAt: shared, eta: null);
    expect(text(withoutRoute), 'A 2,0 km en línea recta · En coche');
    expect(text(withoutRoute, null), 'De camino · En coche');
    // 78 m away.
    expect(text(testLocation(latitude: 40.4341)), 'Has llegado');
  });

  test('tripShortText', () {
    final shared = DateTime(2027, 1, 15, 20);
    final withoutRoute = testLocation(updatedAt: shared, eta: null);

    expect(tripShortText(testLocation(updatedAt: shared), _place), '20:10');
    expect(tripShortText(withoutRoute, _place), '2,0 km');
    expect(tripShortText(withoutRoute, null), '');
    expect(tripShortText(testLocation(latitude: 40.4341), _place), 'Aquí');
  });

  test('formatDistance', () {
    expect(formatDistance(0), '0 m');
    expect(formatDistance(846), '850 m');
    expect(formatDistance(994), '990 m');
    expect(formatDistance(996), '1,0 km');
    expect(formatDistance(1234), '1,2 km');
    expect(formatDistance(12345), '12 km');
  });

  test('travellersSummary', () {
    final onTheWay = Traveller(testMember(), testLocation());
    final arrived = Traveller(
      testMember(),
      testLocation(arrivedAt: DateTime.utc(2027)),
    );

    String summary(List<Traveller> travellers) =>
        travellersSummary(travellers, _place);

    expect(summary([]), 'Nadie está compartiendo su ubicación.');
    expect(summary([onTheWay]), '1 de camino');
    expect(summary([onTheWay, arrived]), '1 de camino · 1 ha llegado');
    expect(summary([arrived, arrived]), '2 han llegado');
  });

  test('what happens when the user leaves the app while sharing', () {
    expect(
      whileSharingText(inBackground: true),
      contains('hasta que pulses Parar'),
    );
    expect(whileSharingText(inBackground: false), contains('pestaña abierta'));
  });
}
