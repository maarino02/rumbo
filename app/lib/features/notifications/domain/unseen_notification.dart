import 'package:rumbo/app/routes.dart';
import 'package:rumbo/features/polls/domain/poll_kind.dart';

/// What a notification tells: the `kind` column of `notifications`.
enum NotificationKind {
  pollOpened('poll_opened'),
  pollClosed('poll_closed'),
  memberJoined('member_joined'),
  eventChanged('event_changed'),
  eventCancelled('event_cancelled'),
  eventReminder('event_reminder'),

  /// New messages in the chat. Not among the news: the number of unread
  /// messages tells about them.
  chatMessage('chat_message'),

  /// The event was repeated: it offers to join the new one (ADR-0010).
  eventRepeated('event_repeated');

  const NotificationKind(this.dbValue);

  final String dbValue;

  /// `null` for a value the app does not know: a kind added after this
  /// version.
  static NotificationKind? fromDb(String value) =>
      values.where((kind) => kind.dbValue == value).firstOrNull;
}

/// A notification the user has not seen yet, with what its text needs. It is
/// read from the database as it is now, so a renamed event shows its new
/// title, as in the push.
class UnseenNotification {
  const UnseenNotification({
    required this.id,
    required this.eventId,
    required this.eventTitle,
    required this.kind,
    required this.createdAt,
    this.pollKind,
    this.pollClosed = false,
    this.hasWinner = false,
    this.actorName,
    this.dateChanged = false,
    this.placeChanged = false,
    this.eventStartsAt,
    this.repeatId,
  });

  final String id;
  final String eventId;
  final String eventTitle;
  final NotificationKind kind;
  final DateTime createdAt;

  /// Only for polls.
  final PollKind? pollKind;
  final bool pollClosed;
  final bool hasWinner;

  /// Who joined, for [NotificationKind.memberJoined].
  final String? actorName;

  /// Only for [NotificationKind.eventChanged]: one of them, or both.
  final bool dateChanged;
  final bool placeChanged;

  /// The start that a [NotificationKind.eventReminder] is about.
  final DateTime? eventStartsAt;

  /// The new event of a [NotificationKind.eventRepeated]. [eventId] and
  /// [eventTitle] are the ones of the old event, the only one the user can
  /// see.
  final String? repeatId;

  /// The screen it opens: the invitation for a repetition, and the event for
  /// the rest. The same as `PushMessage.route`.
  String get route => switch (repeatId) {
    final String repeatId => AppRoutes.joinRepeat(repeatId),
    null => AppRoutes.event(eventId),
  };

  /// Whether telling it no longer helps: "vote" in a poll that is already
  /// closed, or "starts soon" for an event that has started.
  bool isOutdatedAt(DateTime now) => switch (kind) {
    NotificationKind.pollOpened => pollClosed,
    NotificationKind.eventReminder =>
      eventStartsAt != null && !eventStartsAt!.isAfter(now),
    _ => false,
  };
}
