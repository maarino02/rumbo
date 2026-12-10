import 'package:flutter/foundation.dart';

/// Where an event takes place: a name, coordinates or both.
///
/// A name alone is a place the members already know ("Ana's place"), and
/// coordinates alone are a point tapped on the map.
@immutable
class Place {
  /// The asserts repeat the `CHECK` constraints of `events`, so a wrong place
  /// is caught in development before it reaches the database.
  const Place({this.name, this.latitude, this.longitude})
    : assert(
        (latitude == null) == (longitude == null),
        'Latitude and longitude go together',
      ),
      assert(
        name != null || latitude != null,
        'A place needs a name or coordinates',
      );

  final String? name;
  final double? latitude;
  final double? longitude;

  /// The most characters a name can have (`CHECK` on `events`), counted as
  /// PostgreSQL's char_length counts them: by runes.
  static const maxNameLength = 200;

  bool get hasCoordinates => latitude != null;

  @override
  bool operator ==(Object other) =>
      other is Place &&
      other.name == name &&
      other.latitude == latitude &&
      other.longitude == longitude;

  @override
  int get hashCode => Object.hash(name, latitude, longitude);

  @override
  String toString() =>
      'Place(name: $name, latitude: $latitude, longitude: $longitude)';
}
