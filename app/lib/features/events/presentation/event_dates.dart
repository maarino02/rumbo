import 'package:intl/intl.dart';

/// The dates of an event as the app shows them, in the device's time zone:
///
/// - Same day: `sáb, 15 ene · 20:00–22:00`
/// - Several days: `sáb, 15 ene, 20:00 – dom, 16 ene, 02:00`
/// - Without an end time ([openEnded]): `sáb, 15 ene · desde las 20:00`
///
/// The year is added only when it is not the year of [now]. Without dates
/// (still being voted), `Fecha por decidir`.
// openEnded is required, so no screen can forget it and show an end that
// nobody chose.
String formatEventDates(
  DateTime? startsAt,
  DateTime? endsAt,
  DateTime now, {
  required bool openEnded,
}) {
  if (startsAt == null || endsAt == null) return 'Fecha por decidir';
  final start = startsAt.toLocal();
  if (openEnded) {
    return '${formatDay(start, now)} · desde las ${formatTime(start)}';
  }
  final end = endsAt.toLocal();
  final sameDay =
      start.year == end.year &&
      start.month == end.month &&
      start.day == end.day;
  return sameDay
      ? '${formatDay(start, now)} · ${formatTime(start)}–${formatTime(end)}'
      : '${formatEventDateTime(start, now)} – ${formatEventDateTime(end, now)}';
}

/// One date with its time, like `vie, 15 ene, 20:00`, in local time. The year
/// is added only when it is not the year of [now].
String formatEventDateTime(DateTime dateTime, DateTime now) {
  final local = dateTime.toLocal();
  return '${formatDay(local, now)}, ${formatTime(local)}';
}

/// Only the day of [date], in local time, like `vie, 15 ene`. The year is
/// added only when it is not the year of [now].
// The locale is explicit: the format does not depend on a global setting.
String formatDay(DateTime date, DateTime now) => DateFormat(
  date.year == now.toLocal().year ? 'EEE, d MMM' : 'EEE, d MMM y',
  'es',
).format(date);

/// Only the time, like `20:05`, in local time.
// HH:mm and not DateFormat.Hm: in Spanish, Hm has no leading zero (2:00).
String formatTime(DateTime dateTime) =>
    DateFormat('HH:mm', 'es').format(dateTime.toLocal());
