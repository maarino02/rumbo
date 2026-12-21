import 'package:rumbo/features/events/domain/event.dart';

/// The user's events, split the way the home screen shows them.
///
/// A record: an anonymous, immutable group of named values, like a named
/// tuple in Python. Enough for a return value that needs no methods.
typedef MyEvents = ({
  List<Event> upcoming,
  List<Event> cancelled,
  List<Event> undated,
  List<Event> past,
});

/// Splits [events] at [now]: an event is past once it has ended, so an event
/// that is happening now is still upcoming. A cancelled one has its own list
/// until then, so that nobody misses it among the ones that go on.
///
/// [now] is a parameter, not `DateTime.now()`, so the result does not depend
/// on when it runs. The phone's clock is fine here: it only decides how the
/// list looks, never who can see what.
MyEvents groupMyEvents(Iterable<Event> events, DateTime now) {
  final upcoming = <Event>[];
  final cancelled = <Event>[];
  final undated = <Event>[];
  final past = <Event>[];
  for (final event in events) {
    final group = switch (event) {
      _ when event.isOverAt(now) => past,
      Event(isCancelled: true) => cancelled,
      Event(startsAt: null) => undated,
      _ => upcoming,
    };
    group.add(event);
  }
  // Soonest first; past ones, most recent first.
  upcoming.sort((a, b) => a.startsAt!.compareTo(b.startsAt!));
  // The ones without a date go last: nobody had a day in mind.
  cancelled.sort(
    (a, b) => switch ((a.startsAt, b.startsAt)) {
      (final a?, final b?) => a.compareTo(b),
      (null, null) => 0,
      (null, _) => 1,
      (_, null) => -1,
    },
  );
  past.sort((a, b) => b.startsAt!.compareTo(a.startsAt!));
  return (
    upcoming: upcoming,
    cancelled: cancelled,
    undated: undated,
    past: past,
  );
}
