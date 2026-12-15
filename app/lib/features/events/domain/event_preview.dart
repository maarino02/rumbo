/// What an invitation link shows before joining: enough to decide, nothing
/// that needs being a member (no id, no description, no members).
class EventPreview {
  const EventPreview({
    required this.title,
    required this.organizerName,
    required this.isMember,
    this.startsAt,
    this.endsAt,
    this.openEnded = false,
    this.placeName,
  });

  /// A row returned by the `event_preview` database function.
  factory EventPreview.fromJson(Map<String, dynamic> json) => EventPreview(
    title: json['title'] as String,
    organizerName: json['organizer_name'] as String,
    isMember: json['is_member'] as bool,
    startsAt: _date(json['starts_at']),
    endsAt: _date(json['ends_at']),
    openEnded: json['open_ended'] as bool,
    placeName: json['place_name'] as String?,
  );

  final String title;
  final String organizerName;

  /// Whether the user already belongs to the event.
  final bool isMember;
  final DateTime? startsAt;
  final DateTime? endsAt;

  /// Whether the event has no end time: then [endsAt] is not shown.
  final bool openEnded;
  final String? placeName;

  static DateTime? _date(Object? value) =>
      value == null ? null : DateTime.parse(value as String);
}
