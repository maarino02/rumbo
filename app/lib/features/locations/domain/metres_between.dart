import 'package:latlong2/latlong.dart';

// On a sphere, like private.distance_m() in the database, with a slightly
// larger radius: the app never offers what the database would reject for
// being too far.
const _distance = Distance(roundResult: false, calculator: Haversine());

/// Metres between two points in a straight line.
double metresBetween(LatLng a, LatLng b) => _distance(a, b);
