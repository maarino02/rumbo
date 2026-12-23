import 'package:rumbo/features/events/domain/event.dart';
import 'package:rumbo/features/events/domain/event_edit.dart';

/// The dates proposed for a repetition of [event] (ADR-0010): the same weekday
/// and time, in the first week that is still to come at [now], and the same
/// length. Without dates, none: a poll can decide them again.
///
/// The weeks are counted in local time, on the calendar: across a change to
/// or from summer time, 20:00 stays 20:00, which adding 7 × 24 hours would
/// not do.
EventDates repeatDates(Event event, DateTime now) {
  final (startsAt, endsAt) = (event.startsAt, event.endsAt);
  if (startsAt == null || endsAt == null) return noDates;
  final length = endsAt.difference(startsAt);
  final start = startsAt.toLocal();

  // The day overflows into the next months on its own: DateTime(2027, 1, 35)
  // is the 4th of February.
  DateTime weeksLater(int weeks) => DateTime(
    start.year,
    start.month,
    start.day + 7 * weeks,
    start.hour,
    start.minute,
  );

  // A first guess from the days gone by, so that an event of years ago does
  // not need a loop of hundreds of weeks. It is at most one week short.
  final daysGone = now.difference(start).inDays;
  var weeks = daysGone < 7 ? 1 : daysGone ~/ 7;
  while (!weeksLater(weeks).isAfter(now)) {
    weeks++;
  }
  final newStart = weeksLater(weeks);
  return (
    startsAt: newStart.toUtc(),
    endsAt: newStart.add(length).toUtc(),
    openEnded: event.openEnded,
  );
}
