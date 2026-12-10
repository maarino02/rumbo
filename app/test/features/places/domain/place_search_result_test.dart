import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/features/places/domain/place.dart';
import 'package:rumbo/features/places/domain/place_search_result.dart';

PlaceSearchResult _result({String name = '', String address = ''}) =>
    PlaceSearchResult(
      name: name,
      address: address,
      latitude: 40.4155,
      longitude: -3.7074,
    );

void main() {
  group('toPlace', () {
    test('keeps the name and the coordinates', () {
      expect(
        _result(name: 'Plaza Mayor', address: 'Plaza Mayor, Madrid').toPlace(),
        const Place(name: 'Plaza Mayor', latitude: 40.4155, longitude: -3.7074),
      );
    });

    test('without a name, takes the first part of the address', () {
      final place = _result(
        address: 'Calle de Alcalá 42, Centro, Madrid, España',
      ).toPlace();

      expect(place.name, 'Calle de Alcalá 42');
    });

    test('cuts the name to 200 characters, counting emoji as one', () {
      final place = _result(name: '📍' * 250).toPlace();

      expect(place.name!.runes, hasLength(200));
    });

    test('without a name or an address, keeps only the coordinates', () {
      final place = _result().toPlace();

      expect(place.name, isNull);
      expect(place.hasCoordinates, isTrue);
    });
  });
}
