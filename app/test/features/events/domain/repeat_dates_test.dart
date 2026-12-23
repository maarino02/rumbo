import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/features/events/domain/event_edit.dart';
import 'package:rumbo/features/events/domain/event_length.dart';
import 'package:rumbo/features/events/domain/repeat_dates.dart';

import '../../../helpers/fake_events_repository.dart';

void main() {
  // In local time, as the user sees them: the weeks are counted on the
  // calendar of the device.
  final friday = DateTime(2027, 1, 15, 20);

  test('the same weekday and time in the next week, with the same length', () {
    final event = testEvent(
      startsAt: friday.toUtc(),
      endsAt: friday.add(const Duration(hours: 3)).toUtc(),
    );
    final dates = repeatDates(event, DateTime(2027, 1, 16, 10));

    expect(dates.startsAt!.toLocal(), DateTime(2027, 1, 22, 20));
    expect(dates.endsAt!.toLocal(), DateTime(2027, 1, 22, 23));
    expect(dates.openEnded, isFalse);
  });

  test('an event of long ago comes back in the first week still to come', () {
    final event = testEvent(startsAt: friday.toUtc());
    final now = DateTime(2029, 6, 6, 12);
    final start = repeatDates(event, now).startsAt!.toLocal();

    expect(start.isAfter(now), isTrue);
    expect(start.difference(now), lessThan(const Duration(days: 7)));
    expect((start.weekday, start.hour, start.minute), (DateTime.friday, 20, 0));
  });

  test('a start that is just now is already gone: the week after', () {
    final event = testEvent(startsAt: friday.toUtc());
    final dates = repeatDates(event, DateTime(2027, 1, 22, 20));
    expect(dates.startsAt!.toLocal(), DateTime(2027, 1, 29, 20));
  });

  test('an event still to come is repeated the week after it', () {
    final event = testEvent(startsAt: friday.toUtc());
    final dates = repeatDates(event, DateTime(2027, 1, 10));
    expect(dates.startsAt!.toLocal(), DateTime(2027, 1, 22, 20));
  });

  test('the time stays across a change of summer time', () {
    // In Spain the clocks go forward on the 28th of March of 2027.
    final event = testEvent(startsAt: DateTime(2027, 3, 26, 20).toUtc());
    final dates = repeatDates(event, DateTime(2027, 3, 27));
    expect(dates.startsAt!.toLocal(), DateTime(2027, 4, 2, 20));
  });

  test('without an end time, it still has none', () {
    final event = testEvent(startsAt: friday.toUtc(), openEnded: true);
    final dates = repeatDates(event, DateTime(2027, 1, 16));
    expect(dates.openEnded, isTrue);
    expect(dates.endsAt!.difference(dates.startsAt!), openEndedLength);
  });

  test('without dates, none', () {
    final event = testEvent(undated: true);
    expect(repeatDates(event, DateTime(2027, 1, 16)), noDates);
  });
}
