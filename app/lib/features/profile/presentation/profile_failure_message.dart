import 'package:rumbo/features/profile/domain/profile_failure.dart';

/// The text shown to the user for each [ProfileFailure].
String profileFailureMessage(ProfileFailure failure) => switch (failure) {
  ProfileFailure.invalidName =>
    'El nombre no es válido. Usa entre 1 y 50 caracteres.',
  ProfileFailure.unsupportedImage =>
    'Ese formato de imagen no es compatible. Usa una foto JPG, PNG o WebP.',
  ProfileFailure.imageTooLarge =>
    'La foto es demasiado grande. Prueba con otra.',
  ProfileFailure.network =>
    'No hay conexión con el servidor. Comprueba tu conexión a internet.',
  ProfileFailure.unknown => 'Algo ha fallado. Vuelve a intentarlo.',
};
