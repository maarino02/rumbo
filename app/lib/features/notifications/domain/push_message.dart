/// A push notification about an event, as it reached this device.
class PushMessage {
  const PushMessage({required this.eventId, this.kind, this.title, this.body});

  final String eventId;

  /// The `kind` of the notification. `null` from a server older than it, or
  /// when only the event is known, as with a tap on the web.
  final String? kind;
  final String? title;
  final String? body;

  /// Whether it is about new messages, and so opens the chat (ADR-0009).
  bool get opensChat => kind == 'chat_message';
}
