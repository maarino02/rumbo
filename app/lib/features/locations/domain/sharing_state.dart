import 'package:flutter/foundation.dart';
import 'package:rumbo/features/locations/domain/travel_mode.dart';

/// Whether this device is sharing the position of the user.
@immutable
sealed class SharingState {
  const SharingState();
}

/// Not sharing. [reason] says why it stopped when the user did not ask for
/// it, or why it could not start.
final class SharingOff extends SharingState {
  const SharingOff([this.reason]);

  final SharingStopReason? reason;

  @override
  bool operator ==(Object other) =>
      other is SharingOff && other.reason == reason;

  @override
  int get hashCode => reason.hashCode;

  @override
  String toString() => 'SharingOff($reason)';
}

/// Sharing in an event: one at a time.
final class SharingOn extends SharingState {
  const SharingOn({
    required this.eventId,
    required this.travelMode,
    required this.phase,
  });

  final String eventId;
  final TravelMode travelMode;
  final SharingPhase phase;

  @override
  bool operator ==(Object other) =>
      other is SharingOn &&
      other.eventId == eventId &&
      other.travelMode == travelMode &&
      other.phase == phase;

  @override
  int get hashCode => Object.hash(eventId, travelMode, phase);

  @override
  String toString() => 'SharingOn($eventId, $travelMode, $phase)';
}

enum SharingPhase {
  /// Waiting for the permission, the first position or its answer.
  starting,

  /// At least one position was shared.
  sharing,

  /// The app is in the background: nothing is read or sent until it returns.
  paused,
}

enum SharingStopReason {
  /// The user did not give the permission, but can be asked again.
  permissionDenied,

  /// Only the settings of the app or the browser can give the permission.
  permissionDeniedForever,

  /// Location is turned off for the whole device.
  locationDisabled,

  /// The event no longer takes the position of the user: its window closed,
  /// they answered "not going", they left it or it was deleted.
  notAllowed,
}
