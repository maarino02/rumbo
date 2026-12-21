import 'package:flutter/foundation.dart';
import 'package:rumbo/features/locations/domain/shared_position.dart';
import 'package:rumbo/features/locations/domain/travel_mode.dart';

/// Whether this device is sharing the position of the user.
@immutable
sealed class SharingState {
  const SharingState();
}

/// Not sharing.
final class SharingOff extends SharingState {
  const SharingOff() : reason = null, eventId = null;

  /// The user did not ask to stop, or it could not start.
  const SharingOff.because(
    SharingStopReason this.reason, {
    required String this.eventId,
  });

  final SharingStopReason? reason;

  /// The event the [reason] is about.
  final String? eventId;

  @override
  bool operator ==(Object other) =>
      other is SharingOff && other.reason == reason && other.eventId == eventId;

  @override
  int get hashCode => Object.hash(reason, eventId);

  @override
  String toString() => 'SharingOff($reason, $eventId)';
}

/// Sharing in an event: one at a time.
final class SharingOn extends SharingState {
  const SharingOn({
    required this.eventId,
    required this.travelMode,
    required this.phase,
    this.last,
  });

  final String eventId;
  final TravelMode travelMode;
  final SharingPhase phase;

  /// The last position the others can see, or `null` before the first one.
  final SharedPosition? last;

  @override
  bool operator ==(Object other) =>
      other is SharingOn &&
      other.eventId == eventId &&
      other.travelMode == travelMode &&
      other.phase == phase &&
      other.last == last;

  @override
  int get hashCode => Object.hash(eventId, travelMode, phase, last);

  @override
  String toString() => 'SharingOn($eventId, $travelMode, $phase)';
}

enum SharingPhase {
  /// Waiting for the permission, if it has to be asked.
  requesting,

  /// Reading the position: waiting for the first one or its answer.
  locating,

  /// At least one position was shared.
  sharing,

  /// The app is in the background: nothing is read or sent until it returns.
  paused;

  /// Whether nobody sees the position yet.
  bool get isStarting => this == requesting || this == locating;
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
