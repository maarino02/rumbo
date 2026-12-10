import 'package:flutter/foundation.dart';
import 'package:rumbo/features/places/domain/place.dart';

/// A place found by a search, as shown in the list of results.
@immutable
class PlaceSearchResult {
  const PlaceSearchResult({
    required this.name,
    required this.address,
    required this.latitude,
    required this.longitude,
  });

  /// Reads one result of Nominatim's `jsonv2` format, where the coordinates
  /// are strings. Throws a [FormatException] if they are not numbers.
  factory PlaceSearchResult.fromNominatim(Map<String, dynamic> json) =>
      PlaceSearchResult(
        name: (json['name'] as String?)?.trim() ?? '',
        address: (json['display_name'] as String?)?.trim() ?? '',
        latitude: double.parse(json['lat'] as String),
        longitude: double.parse(json['lon'] as String),
      );

  /// The short name, such as "Plaza Mayor". Empty for places without one,
  /// such as a street address.
  final String name;

  /// The full address, such as "Plaza Mayor, Sol, Centro, Madrid, 28012,
  /// España". It tells apart places with the same name.
  final String address;

  final double latitude;
  final double longitude;

  /// The most characters a place name can have (`CHECK` on `events`).
  static const maxNameLength = 200;

  /// The place to save in an event.
  ///
  /// Its name is [name] or, if empty, the first part of [address] (for a
  /// street address, the street and number), cut to [maxNameLength]
  /// characters.
  Place toPlace() {
    final fullName = name.isNotEmpty ? name : address.split(',').first.trim();
    // Characters (runes), as PostgreSQL's char_length counts them, and not
    // UTF-16 code units, which `length` counts: "📍" is 1 and not 2.
    final placeName = String.fromCharCodes(fullName.runes.take(maxNameLength))
        .trim();
    return Place(
      name: placeName.isEmpty ? null : placeName,
      latitude: latitude,
      longitude: longitude,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is PlaceSearchResult &&
      other.name == name &&
      other.address == address &&
      other.latitude == latitude &&
      other.longitude == longitude;

  @override
  int get hashCode => Object.hash(name, address, latitude, longitude);

  @override
  String toString() =>
      'PlaceSearchResult(name: $name, address: $address, '
      'latitude: $latitude, longitude: $longitude)';
}
