import 'package:rumbo/features/events/domain/event_failure.dart';

/// The text shown to the user for each [EventFailure].
///
/// No default case: a new [EventFailure] is a compile error here until it
/// gets its own message.
String eventFailureMessage(EventFailure failure) => switch (failure) {
  EventFailure.invalidData =>
    'Algún dato de la quedada no es válido. Revísalo y vuelve a intentarlo.',
  EventFailure.notFound =>
    'No hemos encontrado la quedada. Puede que la hayan borrado.',
  EventFailure.invalidInvite =>
    'Este enlace de invitación ya no es válido. Pide uno nuevo a quien te '
        'invitó.',
  EventFailure.network =>
    'No hay conexión con el servidor. Comprueba tu conexión a internet.',
  EventFailure.unknown => 'Algo ha fallado. Vuelve a intentarlo.',
};
