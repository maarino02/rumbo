import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/features/events/domain/place.dart';

void main() {
  test('accepts a name, coordinates or both', () {
    expect(const Place(name: 'Casa de Ana').hasCoordinates, isFalse);
    expect(const Place(latitude: 40, longitude: -3).hasCoordinates, isTrue);
    expect(
      const Place(name: 'Sol', latitude: 40, longitude: -3).hasCoordinates,
      isTrue,
    );
  });

  // Not const: a const constructor call would check the asserts at compile
  // time, and this file would not compile.
  test('rejects a latitude without a longitude in development', () {
    double? longitude;
    expect(
      () => Place(latitude: 40, longitude: longitude),
      throwsA(isA<AssertionError>()),
    );
  });

  test('rejects an empty place in development', () {
    String? name;
    expect(() => Place(name: name), throwsA(isA<AssertionError>()));
  });
}
