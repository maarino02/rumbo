/// Validation of the event form.
///
/// The same limits as the `CHECK` constraints of `events`, checked in the app
/// only to give feedback before sending: the database still has the last
/// word. Each function returns the error to show, or `null` if valid.
library;

const maxTitleLength = 100;
const maxDescriptionLength = 1000;
const maxPlaceNameLength = 200;

String? validateTitle(String? value) {
  final title = value?.trim() ?? '';
  if (title.isEmpty) return 'Ponle un título';
  // `runes` counts code points, like `char_length` in PostgreSQL.
  if (title.runes.length > maxTitleLength) {
    return 'Usa como máximo $maxTitleLength caracteres';
  }
  return null;
}

/// Optional: blank is valid and is saved as no description.
String? validateDescription(String? value) =>
    _maxLength(value, maxDescriptionLength);

/// Optional: blank is valid and is saved as no place.
String? validatePlaceName(String? value) =>
    _maxLength(value, maxPlaceNameLength);

String? _maxLength(String? value, int max) =>
    (value?.trim().runes.length ?? 0) > max
    ? 'Usa como máximo $max caracteres'
    : null;

/// The start of an event, as chosen by the user. Rules the database does not
/// check (it does not know "now") or checks too late to explain.
///
/// A start in the past is rejected only for a new event: an existing one can
/// be in the past and still need a correction.
String? validateEventStart(
  DateTime? startsAt,
  DateTime now, {
  required bool isNew,
}) {
  if (startsAt == null) return 'Elige cuándo empieza';
  if (isNew && startsAt.isBefore(now)) return 'Esa fecha ya ha pasado';
  return null;
}

String? validateEventEnd(DateTime startsAt, DateTime endsAt) =>
    endsAt.isAfter(startsAt) ? null : 'Tiene que terminar después de empezar';
