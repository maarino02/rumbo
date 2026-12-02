import 'package:rumbo/features/events/domain/event.dart';

/// The user's events, split the way the home screen shows them.
///
/// A record: an anonymous, immutable group of named values, like a named
/// tuple in Python. Enough for a return value that needs no methods.
typedef MyEvents = ({
  List<Event> upcoming,
  List<Event> undated,
  List<Event> past,
});

/// Splits [events] at [now]: an event is past once it has ended, so an event
/// that is happening now is still upcoming.
///
/// [now] is a parameter, not `DateTime.now()`, so the result does not depend
/// on when it runs. The phone's clock is fine here: it only decides how the
/// list looks, never who can see what.
MyEvents groupMyEvents(Iterable<Event> events, DateTime now) {
  final upcoming = <Event>[];
  final undated = <Event>[];
  final past = <Event>[];
  for (final event in events) {
    switch (event.endsAt) {
      case null:
        undated.add(event);
      case final endsAt when endsAt.isBefore(now):
        past.add(event);
      default:
        upcoming.add(event);
    }
  }
  // Soonest first; past ones, most recent first.
  upcoming.sort((a, b) => a.startsAt!.compareTo(b.startsAt!));
  past.sort((a, b) => b.startsAt!.compareTo(a.startsAt!));
  return (upcoming: upcoming, undated: undated, past: past);
}
