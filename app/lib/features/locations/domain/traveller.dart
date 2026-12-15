import 'package:flutter/foundation.dart';
import 'package:rumbo/features/events/domain/event_member.dart';
import 'package:rumbo/features/locations/domain/live_location.dart';
import 'package:rumbo/features/places/domain/place.dart';

/// A member of an event who is sharing their location.
@immutable
class Traveller {
  const Traveller(this.member, this.location);

  final EventMember member;
  final LiveLocation location;

  @override
  bool operator ==(Object other) =>
      other is Traveller &&
      other.member == member &&
      other.location == location;

  @override
  int get hashCode => Object.hash(member, location);

  @override
  String toString() => 'Traveller(${member.profile.displayName}, $location)';
}

/// The members who are sharing their location, in the order they arrive at
/// [place]: who is already there, then by expected arrival, and last those
/// without one.
///
/// A location whose member is not known yet is left out: the members arrive
/// through another subscription.
List<Traveller> travellersByArrival(
  Iterable<EventMember> members,
  Iterable<LiveLocation> locations,
  Place? place,
) {
  final byUser = {for (final member in members) member.userId: member};
  int group(LiveLocation location) => location.hasArrivedAt(place)
      ? 0
      : location.expectedArrival != null
      ? 1
      : 2;
  return [
    for (final location in locations)
      if (byUser[location.userId] case final member?)
        Traveller(member, location),
  ]..sort((a, b) {
    final (one, other) = (a.location, b.location);
    final byGroup = group(one).compareTo(group(other));
    if (byGroup != 0) return byGroup;
    final byTime = switch (group(one)) {
      1 => one.expectedArrival!.compareTo(other.expectedArrival!),
      _ => 0,
    };
    if (byTime != 0) return byTime;
    // Always the same order, so that rows do not swap on every position.
    final byName = a.member.profile.displayName.compareTo(
      b.member.profile.displayName,
    );
    return byName != 0 ? byName : one.id.compareTo(other.id);
  });
}
