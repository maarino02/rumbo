import 'package:material_ui/material_ui.dart';
import 'package:rumbo/features/chat/domain/chat_failure.dart';
import 'package:rumbo/features/events/domain/event_member.dart';
import 'package:rumbo/features/events/presentation/event_dates.dart';

/// The text shown to the user for each [ChatFailure].
String chatFailureMessage(ChatFailure failure) => switch (failure) {
  ChatFailure.tooMany =>
    'Has enviado muchos mensajes seguidos. Espera un momento.',
  ChatFailure.notMember => 'Ya no puedes escribir en esta quedada.',
  ChatFailure.invalidMessage => 'El mensaje está vacío o es demasiado largo.',
  ChatFailure.notFound => 'Este mensaje ya no existe.',
  ChatFailure.network =>
    'No hay conexión con el servidor. Comprueba tu conexión a internet.',
  ChatFailure.unknown => 'Algo ha fallado. Vuelve a intentarlo.',
};

/// The name of the author [userId] of a message. Someone who is not among the
/// [members] has left. While they load (`null`), nobody knows.
String authorName(String userId, List<EventMember>? members) {
  if (members == null) return '…';
  final member = members.where((m) => m.userId == userId).firstOrNull;
  return member?.profile.displayName ?? 'Alguien que ya no está';
}

/// The day of some messages: `Hoy`, `Ayer` or `vie, 15 ene`.
String formatChatDay(DateTime dateTime, DateTime now) {
  final (day, today) = (dateTime.toLocal(), now.toLocal());
  if (DateUtils.isSameDay(day, today)) return 'Hoy';
  // The day before by the calendar, not 24 hours ago: on the days the clocks
  // change they are not the same.
  final yesterday = DateTime(today.year, today.month, today.day - 1);
  if (DateUtils.isSameDay(day, yesterday)) return 'Ayer';
  return formatDay(day, today);
}
