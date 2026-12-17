/// A push notification about an event, as it reached this device.
class PushMessage {
  const PushMessage({required this.eventId, this.title, this.body});

  final String eventId;
  final String? title;
  final String? body;
}
