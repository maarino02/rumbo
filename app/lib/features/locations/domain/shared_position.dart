import 'package:flutter/foundation.dart';
import 'package:rumbo/features/locations/domain/device_position.dart';
import 'package:rumbo/features/locations/domain/on_the_way.dart';

/// The last position this device shared, with what the server answered.
@immutable
class SharedPosition with OnTheWay {
  const SharedPosition({
    required this.position,
    required this.estimate,
    required this.updatedAt,
  });

  final DevicePosition position;
  final RouteEstimate estimate;

  /// By the clock of the device, like the hour the user sees next to it.
  @override
  final DateTime updatedAt;

  @override
  double get latitude => position.latitude;
  @override
  double get longitude => position.longitude;
  @override
  int? get distanceM => estimate.distanceM;
  @override
  Duration? get eta => estimate.eta;

  @override
  bool operator ==(Object other) =>
      other is SharedPosition &&
      other.position == position &&
      other.estimate == estimate &&
      other.updatedAt == updatedAt;

  @override
  int get hashCode => Object.hash(position, estimate, updatedAt);

  // Without the coordinates, like DevicePosition.
  @override
  String toString() => 'SharedPosition($updatedAt)';
}
