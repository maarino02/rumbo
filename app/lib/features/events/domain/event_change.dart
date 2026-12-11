import 'package:flutter/foundation.dart';

/// Something that happened to one event, as the real-time subscription
/// reports it.
///
/// Every case means the same for the event on screen, "load it again",
/// except a delete: then there is nothing left to load.
@immutable
sealed class EventChange {
  const EventChange();
}

/// The subscription is ready, for the first time or after the connection
/// came back. Changes may have been missed before it, so the event must be
/// loaded again.
final class EventSubscribed extends EventChange {
  const EventSubscribed();

  @override
  bool operator ==(Object other) => other is EventSubscribed;

  @override
  int get hashCode => (EventSubscribed).hashCode;

  @override
  String toString() => 'EventSubscribed()';
}

/// The event changed: edited by the organizer, or given the result of a
/// poll by the database. The event is loaded again rather than read from
/// the notice, so it is always read in a single way.
final class EventUpdated extends EventChange {
  const EventUpdated();

  @override
  bool operator ==(Object other) => other is EventUpdated;

  @override
  int get hashCode => (EventUpdated).hashCode;

  @override
  String toString() => 'EventUpdated()';
}

/// The event was deleted.
final class EventDeleted extends EventChange {
  const EventDeleted();

  @override
  bool operator ==(Object other) => other is EventDeleted;

  @override
  int get hashCode => (EventDeleted).hashCode;

  @override
  String toString() => 'EventDeleted()';
}
