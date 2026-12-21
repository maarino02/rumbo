import 'package:latlong2/latlong.dart';
import 'package:rumbo/features/locations/domain/metres_between.dart';
import 'package:rumbo/features/places/domain/place.dart';

/// Distance and time left to the event by the route service. Both are `null`
/// when there is no route: the event has no place on the map, or the service
/// failed.
typedef RouteEstimate = ({int? distanceM, Duration? eta});

/// What can be said about a position shared on the way to an event, whoever
/// it belongs to.
///
/// A mixin: a class that uses it `with OnTheWay` only gives the values, and
/// gets the calculations.
mixin OnTheWay {
  /// Closer than this to the place, in metres, someone counts as arrived
  /// without saying so.
  static const arrivedWithinM = 100;

  double get latitude;
  double get longitude;

  /// Distance and time left when the position was shared. See
  /// [RouteEstimate].
  int? get distanceM;
  Duration? get eta;

  /// When the position was shared.
  DateTime get updatedAt;

  /// When they arrive, as computed when they shared the position, or `null`
  /// without a route.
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

  /// Whether the position is at [place], the place of the event.
  bool isNextTo(Place? place) {
    final metres = metresTo(place);
    return metres != null && metres < arrivedWithinM;
  }
}
