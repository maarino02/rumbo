import 'package:intl/intl.dart';

/// The dates of an event as the app shows them, in the device's time zone:
///
/// - Same day: `sáb, 15 ene · 20:00–22:00`
/// - Several days: `sáb, 15 ene, 20:00 – dom, 16 ene, 02:00`
///
/// The year is added only when it is not the year of [now]. Without dates
/// (still being voted), `Fecha por decidir`.
String formatEventDates(DateTime? startsAt, DateTime? endsAt, DateTime now) {
  if (startsAt == null || endsAt == null) return 'Fecha por decidir';
  final start = startsAt.toLocal();
  final end = endsAt.toLocal();
  final localNow = now.toLocal();

  // The locale is explicit: the format does not depend on a global setting.
  String day(DateTime date) => DateFormat(
    date.year == localNow.year ? 'EEE, d MMM' : 'EEE, d MMM y',
    'es',
  ).format(date);
  // HH:mm and not DateFormat.Hm: in Spanish, Hm has no leading zero (2:00).
  String time(DateTime date) => DateFormat('HH:mm', 'es').format(date);

  final sameDay =
      start.year == end.year &&
      start.month == end.month &&
      start.day == end.day;
  return sameDay
      ? '${day(start)} · ${time(start)}–${time(end)}'
      : '${day(start)}, ${time(start)} – ${day(end)}, ${time(end)}';
}
