import 'package:rumbo/features/profile/domain/profile_failure.dart';

/// The text shown to the user for each [ProfileFailure].
String profileFailureMessage(ProfileFailure failure) => switch (failure) {
  ProfileFailure.invalidName =>
    'El nombre no es válido. Usa entre 1 y 50 caracteres.',
  ProfileFailure.network =>
    'No hay conexión con el servidor. Comprueba tu conexión a internet.',
  ProfileFailure.unknown => 'Algo ha fallado. Vuelve a intentarlo.',
};
