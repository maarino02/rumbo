import 'package:rumbo/features/polls/domain/poll_failure.dart';

/// The text shown to the user for each [PollFailure].
///
/// No default case: a new [PollFailure] is a compile error here until it gets
/// its own message.
String pollFailureMessage(PollFailure failure) => switch (failure) {
  PollFailure.closed => 'La votación ya está cerrada.',
  PollFailure.notFound =>
    'No hemos encontrado la votación. Puede que la hayan borrado.',
  PollFailure.invalidData =>
    'Algún dato de la votación no es válido. Revísalo y vuelve a intentarlo.',
  PollFailure.network =>
    'No hay conexión con el servidor. Comprueba tu conexión a internet.',
  PollFailure.unknown => 'Algo ha fallado. Vuelve a intentarlo.',
};
