import 'package:flutter/foundation.dart';
import 'package:rumbo/features/locations/domain/live_location.dart';

/// Something that happened to the live locations of an event, as the
/// real-time subscription reports it.
@immutable
sealed class LocationsChange {
  const LocationsChange();
}

/// The subscription is ready, for the first time or after the connection
/// came back. Changes may have been missed before it, so the locations must
/// be loaded again.
final class LocationsSubscribed extends LocationsChange {
  const LocationsSubscribed();

  @override
  bool operator ==(Object other) => other is LocationsSubscribed;

  @override
  int get hashCode => (LocationsSubscribed).hashCode;

  @override
  String toString() => 'LocationsSubscribed()';
}

/// Something changed and the notice could not be read, so the locations must
/// be loaded again.
final class LocationsChanged extends LocationsChange {
  const LocationsChanged();

  @override
  bool operator ==(Object other) => other is LocationsChanged;

  @override
  int get hashCode => (LocationsChanged).hashCode;

  @override
  String toString() => 'LocationsChanged()';
}

/// An attendee shared a position, the first one or a new one, or said they
/// had arrived. The notice carries the whole row: nothing else to load.
final class LocationShared extends LocationsChange {
  const LocationShared(this.location);

  final LiveLocation location;

  @override
  bool operator ==(Object other) =>
      other is LocationShared && other.location == location;

  @override
  int get hashCode => location.hashCode;

  @override
  String toString() => 'LocationShared($location)';
}

/// An attendee stopped sharing, or the window of the event closed. Deletes
/// cannot be filtered by event, so it may be a location of another event:
/// only the id of the row is known.
final class LocationRemoved extends LocationsChange {
  const LocationRemoved(this.locationId);

  final String locationId;

  @override
  bool operator ==(Object other) =>
      other is LocationRemoved && other.locationId == locationId;

  @override
  int get hashCode => locationId.hashCode;

  @override
  String toString() => 'LocationRemoved($locationId)';
}
