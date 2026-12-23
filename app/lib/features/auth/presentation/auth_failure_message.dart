import 'package:rumbo/features/auth/domain/auth_failure.dart';

/// The text shown to the user for each [AuthFailure].
///
/// The switch has no default case: adding a value to [AuthFailure] is a
/// compile error here until it gets its own message.
String authFailureMessage(AuthFailure failure) => switch (failure) {
  AuthFailure.invalidCredentials =>
    'El correo o la contraseña no son correctos.',
  AuthFailure.emailNotConfirmed =>
    'Todavía no has confirmado tu correo. Abre el enlace que te hemos enviado.',
  AuthFailure.userAlreadyExists =>
    'Ya hay una cuenta con este correo. Inicia sesión.',
  AuthFailure.weakPassword =>
    'La contraseña es demasiado débil. Prueba con otra más larga.',
  AuthFailure.samePassword =>
    'Es la contraseña que ya tienes. Elige una distinta.',
  AuthFailure.invalidEmail => 'El correo no es válido.',
  AuthFailure.tooManyRequests =>
    'Demasiados intentos. Espera unos minutos y vuelve a probar.',
  AuthFailure.invalidLink =>
    'No hemos podido entrar con este enlace: puede que haya caducado, que ya '
        'se haya usado o que se pidiera en otro dispositivo o navegador. Si '
        'era para confirmar tu cuenta, ya está confirmada: inicia sesión.',
  AuthFailure.network =>
    'No hay conexión con el servidor. Comprueba tu conexión a internet.',
  AuthFailure.unknown => 'Algo ha fallado. Vuelve a intentarlo.',
};
