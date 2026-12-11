/// Validation of the form that creates a poll.
///
/// The same rules as `create_poll()` and the policies of `poll_options`,
/// checked in the app only to explain them before sending: the database still
/// has the last word. Each function returns the error to show, or `null` if
/// valid.
library;

/// The limits of `create_poll()`.
const minPollOptions = 2;
const maxPollOptions = 10;

/// How long a new poll stays open unless the organizer changes it.
const defaultPollDuration = Duration(hours: 48);

String? validateOptionCount(int count) =>
    count < minPollOptions ? 'Añade al menos $minPollOptions opciones' : null;

/// The closing time is compared with the clock of the device only to warn
/// early: the database checks it with its own.
String? validatePollClosing(DateTime closesAt, DateTime now) =>
    closesAt.isAfter(now) ? null : 'Tiene que cerrar en el futuro';

/// A date option: it must end after it starts and, as the database requires,
/// start after the poll closes, so nobody votes on a day that has passed.
String? validateDateOption(
  DateTime startsAt,
  DateTime endsAt,
  DateTime closesAt,
) {
  if (!endsAt.isAfter(startsAt)) return 'Tiene que terminar después de empezar';
  if (!startsAt.isAfter(closesAt)) {
    return 'Tiene que empezar después de que cierre la votación';
  }
  return null;
}

/// For each option, whether an earlier one is equal: the database allows it,
/// but two equal options would split the votes. The first of them is valid.
List<String?> duplicateOptionErrors<T>(List<T> options) => [
  for (var i = 0; i < options.length; i++)
    options.indexOf(options[i]) < i ? 'Esta opción está repetida' : null,
];
