import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';
import 'package:rumbo/features/locations/domain/metres_between.dart';

/// A position read from the device, not shared yet.
@immutable
class DevicePosition {
  const DevicePosition({
    required this.latitude,
    required this.longitude,
    required this.accuracyM,
  });

  final double latitude;
  final double longitude;

  /// Radius in metres around the position where the device probably is.
  final double accuracyM;

  /// Metres to [other] in a straight line.
  double metresTo(DevicePosition other) => metresBetween(
    LatLng(latitude, longitude),
    LatLng(other.latitude, other.longitude),
  );

  @override
  bool operator ==(Object other) =>
      other is DevicePosition &&
      other.latitude == latitude &&
      other.longitude == longitude &&
      other.accuracyM == accuracyM;

  @override
  int get hashCode => Object.hash(latitude, longitude, accuracyM);

  // Without the coordinates, so a log never says where someone is.
  @override
  String toString() => 'DevicePosition(accuracyM: $accuracyM)';
}
