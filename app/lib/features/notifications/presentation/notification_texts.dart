import 'package:rumbo/features/notifications/domain/notifications_failure.dart';

/// Why the notifications could not be turned on or off.
String notificationsFailureMessage(
  NotificationsFailure failure, {
  required bool enabling,
}) {
  final what = enabling ? 'activar' : 'desactivar';
  return switch (failure) {
    NotificationsFailure.network =>
      'No hemos podido $what los avisos. Comprueba tu conexión.',
    NotificationsFailure.unknown =>
      'No hemos podido $what los avisos. Inténtalo de nuevo más tarde.',
  };
}

/// Why there are none although the user wants them.
String notificationsBlockedMessage({required bool canOpenSettings}) =>
    canOpenSettings
    ? 'Rumbo no tiene permiso para enviarte avisos. Puedes dárselo en los '
          'ajustes.'
    : 'Tu navegador no deja que Rumbo te envíe avisos. Puedes permitirlo en '
          'los permisos de la página.';
