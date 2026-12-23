import 'package:rumbo/app/routes.dart';

/// A push notification about an event, as it reached this device.
class PushMessage {
  const PushMessage({
    required this.eventId,
    this.kind,
    this.repeatId,
    this.title,
    this.body,
  });

  final String eventId;

  /// The `kind` of the notification. `null` from a server older than it, or
  /// when only the event is known, as with a tap on the web.
  final String? kind;

  /// The new event, for a repetition: [eventId] is the old one (ADR-0010).
  final String? repeatId;
  final String? title;
  final String? body;

  /// Whether it is about new messages, and so opens the chat (ADR-0009).
  bool get opensChat => kind == 'chat_message';

  /// The screen it opens: the chat for new messages, the invitation for a
  /// repetition, and the event for the rest.
  String get route => switch ((kind, repeatId)) {
    ('chat_message', _) => AppRoutes.chat(eventId),
    ('event_repeated', final String repeatId) => AppRoutes.joinRepeat(repeatId),
    _ => AppRoutes.event(eventId),
  };
}
