import 'package:rumbo/features/polls/domain/poll_kind.dart';

/// What a notification tells: the `kind` column of `notifications`.
enum NotificationKind {
  pollOpened('poll_opened'),
  pollClosed('poll_closed'),
  memberJoined('member_joined');

  const NotificationKind(this.dbValue);

  final String dbValue;

  /// Throws a [FormatException] for a value the app does not know.
  static NotificationKind fromDb(String value) => values.firstWhere(
    (kind) => kind.dbValue == value,
    orElse: () => throw FormatException('Unknown notification kind: $value'),
  );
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

  /// "Vote" for a poll that is already closed: telling it would only send the
  /// user to a vote they can no longer take part in.
  bool get isOutdated => kind == NotificationKind.pollOpened && pollClosed;
}
