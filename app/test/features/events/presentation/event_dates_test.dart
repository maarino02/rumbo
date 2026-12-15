import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:rumbo/features/events/presentation/event_dates.dart';

void main() {
  // In the app the localization delegates load the Spanish formats; a unit
  // test has no app, so it loads them itself.
  setUpAll(() => initializeDateFormatting('es'));

  // Local times (DateTime(...), not DateTime.utc(...)): the function shows
  // local time, and the result must not depend on the time zone of the
  // machine running the tests.
  final now = DateTime(2027, 1, 10, 12);

  test('an event within one day shows the day once', () {
    expect(
      formatEventDates(
        DateTime(2027, 1, 15, 20),
        DateTime(2027, 1, 15, 22),
        now,
        openEnded: false,
      ),
      'vie, 15 ene · 20:00–22:00',
    );
  });

  test('an event over several days shows both days', () {
    expect(
      formatEventDates(
        DateTime(2027, 1, 15, 22),
        DateTime(2027, 1, 16, 2),
        now,
        openEnded: false,
      ),
      'vie, 15 ene, 22:00 – sáb, 16 ene, 02:00',
    );
  });

  test('the year is shown only when it is not the current one', () {
    expect(
      formatEventDates(
        DateTime(2028, 3, 4, 9),
        DateTime(2028, 3, 4, 11),
        now,
        openEnded: false,
      ),
      'sáb, 4 mar 2028 · 09:00–11:00',
    );
  });

  test('without an end time, only from when', () {
    expect(
      formatEventDates(
        DateTime(2027, 1, 15, 20),
        DateTime(2027, 1, 16, 4),
        now,
        openEnded: true,
      ),
      'vie, 15 ene · desde las 20:00',
    );
  });

  test('UTC dates are shown in local time', () {
    final start = DateTime(2027, 1, 15, 20);
    final end = DateTime(2027, 1, 15, 22);

    expect(
      formatEventDates(start.toUtc(), end.toUtc(), now, openEnded: false),
      formatEventDates(start, end, now, openEnded: false),
    );
  });

  test('an event without dates is still being decided', () {
    expect(
      formatEventDates(null, null, now, openEnded: false),
      'Fecha por decidir',
    );
  });

  test('a single date shows its day and time', () {
    expect(
      formatEventDateTime(DateTime(2027, 1, 15, 8, 5), now),
      'vie, 15 ene, 08:05',
    );
    expect(
      formatEventDateTime(DateTime(2028, 3, 4, 9), now),
      'sáb, 4 mar 2028, 09:00',
    );
  });
}
