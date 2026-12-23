import 'package:rumbo/features/notifications/domain/notifications_failure.dart';
import 'package:rumbo/features/notifications/domain/unseen_notification.dart';
import 'package:rumbo/features/polls/domain/poll_kind.dart';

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

/// The line below the title of the event: the same as in the push, written by
/// `supabase/functions/send-notifications/messages.ts`.
String notificationText(UnseenNotification notification) {
  final kind = notification.pollKind ?? PollKind.date;
  final (decided, withArticle, ofThe) = switch (kind) {
    PollKind.date => ('fecha', 'la fecha', 'de la fecha'),
    PollKind.place => ('sitio', 'el sitio', 'del sitio'),
  };
  return switch (notification.kind) {
    NotificationKind.memberJoined =>
      '${notification.actorName ?? 'Alguien'} se ha unido',
    NotificationKind.pollOpened => 'Vota $withArticle',
    NotificationKind.pollClosed =>
      notification.hasWinner
          ? 'Ya hay $decided'
          : 'La votación $ofThe ha terminado sin votos',
    NotificationKind.eventChanged => switch (notification) {
      UnseenNotification(dateChanged: true, placeChanged: true) =>
        'Han cambiado la fecha y el sitio',
      UnseenNotification(dateChanged: true) => 'Ha cambiado la fecha o la hora',
      _ => 'Ha cambiado el sitio',
    },
    NotificationKind.eventCancelled => 'Se ha cancelado',
    NotificationKind.eventReminder =>
      'Empieza pronto. Ya puedes compartir tu ubicación',
    NotificationKind.chatMessage => 'Mensajes nuevos en el chat',
    NotificationKind.eventRepeated => 'Se repite. ¿Te apuntas?',
  };
}

/// The message when several things happened while the app was closed.
String newsCountMessage(int count) => 'Tienes $count novedades';
