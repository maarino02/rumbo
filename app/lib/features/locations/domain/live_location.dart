import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';
import 'package:rumbo/features/locations/domain/metres_between.dart';
import 'package:rumbo/features/locations/domain/travel_mode.dart';
import 'package:rumbo/features/places/domain/place.dart';

/// Distance and time left to the event by the route service. Both are `null`
/// when there is no route: the event has no place on the map, or the service
/// failed.
typedef RouteEstimate = ({int? distanceM, Duration? eta});

/// The last position an attendee shared on their way to an event: a row of
/// `live_locations`.
///
/// It only says who with [userId]: their name and photo are in the members
/// of the event.
@immutable
class LiveLocation {
  const LiveLocation({
    required this.id,
    required this.userId,
    required this.latitude,
    required this.longitude,
    required this.accuracyM,
    required this.travelMode,
    required this.updatedAt,
    this.distanceM,
    this.eta,
    this.arrivedAt,
  });

  /// Builds a location from a row, read from the API or received in a
  /// Realtime notice. Throws a [FormatException] if it is not as expected.
  factory LiveLocation.fromJson(Map<String, dynamic> json) => switch (json) {
    // `num`, not `double`: 40.0 travels as 40 in JSON, and Dart reads it as
    // an int, which is not a double.
    {
      'id': final String id,
      'user_id': final String userId,
      'lat': final num latitude,
      'lng': final num longitude,
      'accuracy_m': final num accuracyM,
      'travel_mode': final String travelMode,
      'distance_m': final int? distanceM,
      'eta_s': final int? etaS,
      'updated_at': final String updatedAt,
      'arrived_at': final String? arrivedAt,
    } =>
      LiveLocation(
        id: id,
        userId: userId,
        latitude: latitude.toDouble(),
        longitude: longitude.toDouble(),
        accuracyM: accuracyM.toDouble(),
        travelMode: TravelMode.fromDb(travelMode),
        distanceM: distanceM,
        eta: etaS == null ? null : Duration(seconds: etaS),
        updatedAt: DateTime.parse(updatedAt),
        arrivedAt: arrivedAt == null ? null : DateTime.parse(arrivedAt),
      ),
    _ => throw const FormatException('Unexpected live location'),
  };

  final String id;
  final String userId;
  final double latitude;
  final double longitude;

  /// Radius in metres around the position where the device probably is.
  final double accuracyM;
  final TravelMode travelMode;

  /// Distance and time left by the route service when the position was
  /// shared. See [RouteEstimate].
  final int? distanceM;
  final Duration? eta;

  /// When the position was saved, by the server clock.
  final DateTime updatedAt;

  /// When the attendee said they had arrived, or `null`.
  final DateTime? arrivedAt;

  /// Closer than this to the place, in metres, an attendee counts as arrived
  /// without saying so.
  static const arrivedWithinM = 100;

  /// Up to this distance from the place, in metres, an attendee can say they
  /// have arrived: the group may have agreed on a spot next to it. Same limit
  /// as `mark_arrived()` in the database, which is the one that decides.
  static const canMarkArrivalWithinM = 500;

  /// From this radius on, in metres, the position only says roughly where the
  /// attendee is. It is what the phones give when the user chooses to share an
  /// approximate location.
  static const approximateFromM = 500;

  /// From this age on, a position may no longer be where the attendee is:
  /// they stopped moving, or their phone stopped sending it.
  static const outOfDateAfter = Duration(minutes: 2);

  bool isOutOfDateAt(DateTime now) =>
      now.difference(updatedAt) > outOfDateAfter;

  bool get isApproximate => accuracyM >= approximateFromM;

  /// When the attendee arrives, as computed when they shared the position, or
  /// `null` without a route.
  DateTime? get expectedArrival => switch (eta) {
    final eta? => updatedAt.add(eta),
    null => null,
  };

  /// Metres to [place] in a straight line, or `null` if it has no coordinates.
  ///
  /// Not [distanceM]: the route may be missing, and it can be long for
  /// someone who is around the corner.
  double? metresTo(Place? place) => switch (place) {
    Place(latitude: final lat?, longitude: final lng?) => metresBetween(
      LatLng(latitude, longitude),
      LatLng(lat, lng),
    ),
    _ => null,
  };

  /// Whether the attendee is at [place], the place of the event: they said
  /// so, or they are next to it.
  bool hasArrivedAt(Place? place) {
    if (arrivedAt != null) return true;
    final metres = metresTo(place);
    return metres != null && metres < arrivedWithinM;
  }

  /// Whether the attendee can say they have arrived at [place]. Also when
  /// they already count as arrived for being next to it: saying so is how
  /// they stop sharing new positions.
  bool canMarkArrivalAt(Place? place) {
    if (arrivedAt != null) return false;
    final metres = metresTo(place);
    return metres != null && metres <= canMarkArrivalWithinM;
  }

  @override
  bool operator ==(Object other) =>
      other is LiveLocation &&
      other.id == id &&
      other.userId == userId &&
      other.latitude == latitude &&
      other.longitude == longitude &&
      other.accuracyM == accuracyM &&
      other.travelMode == travelMode &&
      other.distanceM == distanceM &&
      other.eta == eta &&
      other.updatedAt == updatedAt &&
      other.arrivedAt == arrivedAt;

  @override
  int get hashCode => Object.hash(
    id,
    userId,
    latitude,
    longitude,
    accuracyM,
    travelMode,
    distanceM,
    eta,
    updatedAt,
    arrivedAt,
  );

  // Without the coordinates, so a log never says where someone is.
  @override
  String toString() =>
      'LiveLocation(id: $id, userId: $userId, updatedAt: $updatedAt, '
      'arrivedAt: $arrivedAt)';
}
