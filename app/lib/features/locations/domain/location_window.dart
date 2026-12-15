import 'package:flutter/foundation.dart';
import 'package:rumbo/features/events/domain/event.dart';

/// When the members of an event can share their location: from one hour
/// before it starts until one hour after it ends.
///
/// Only to decide what to show, with the clock of the device: the database
/// repeats the rule with its own clock, and that is the one that counts.
@immutable
class LocationWindow {
  const LocationWindow({required this.opensAt, required this.closesAt});

  /// `null` while the event has no date.
  static LocationWindow? of(Event event) => switch (event) {
    Event(:final startsAt?, :final endsAt?) => LocationWindow(
      opensAt: startsAt.subtract(_margin),
      closesAt: endsAt.add(_margin),
    ),
    _ => null,
  };

  static const _margin = Duration(hours: 1);

  final DateTime opensAt;
  final DateTime closesAt;

  bool isOpenAt(DateTime now) => !now.isBefore(opensAt) && !isOverAt(now);

  bool isOverAt(DateTime now) => !now.isBefore(closesAt);
}
