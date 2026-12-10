import 'package:flutter/foundation.dart';
import 'package:rumbo/features/polls/domain/poll_choice.dart';
import 'package:rumbo/features/polls/domain/poll_kind.dart';

/// A date or place poll of an event, with its options and their votes: a row
/// of `polls` with `poll_options` and `poll_votes` embedded.
@immutable
class Poll {
  Poll({
    required this.id,
    required this.eventId,
    required this.kind,
    required this.closesAt,
    required List<PollOption> options,
    this.closedAt,
    this.winningOptionId,
  }) : options = List.unmodifiable(
         // Copied before sorting, so the caller's list is left untouched.
         <PollOption>[...options]
           ..sort((a, b) => a.position.compareTo(b.position)),
       );

  /// Builds a poll from a row as PostgREST returns it, with
  /// `poll_options(..., poll_votes(...))` embedded.
  factory Poll.fromJson(Map<String, dynamic> json) {
    final kind = PollKind.fromDb(json['kind'] as String);
    final closedAt = json['closed_at'] as String?;
    return Poll(
      id: json['id'] as String,
      eventId: json['event_id'] as String,
      kind: kind,
      closesAt: DateTime.parse(json['closes_at'] as String),
      closedAt: closedAt == null ? null : DateTime.parse(closedAt),
      winningOptionId: json['winning_option_id'] as String?,
      options: [
        for (final option in json['poll_options'] as List<dynamic>)
          PollOption.fromJson(kind, option as Map<String, dynamic>),
      ],
    );
  }

  final String id;
  final String eventId;
  final PollKind kind;

  /// When the poll closes on its own, in UTC.
  final DateTime closesAt;

  /// When it was closed, by the job or by its organizer. `null` while open.
  final DateTime? closedAt;

  /// `null` while open, and also after closing if nobody voted.
  final String? winningOptionId;

  /// In the order the organizer chose (by position).
  final List<PollOption> options;

  /// Whether the database has closed the poll.
  bool get isClosed => closedAt != null;

  /// Whether the poll takes votes at [now]. The database decides with its own
  /// clock; the app only uses this to show the poll, so a wrong clock on the
  /// phone cannot open a closed poll, only show it wrongly.
  bool isOpenAt(DateTime now) => closedAt == null && closesAt.isAfter(now);

  PollOption? get winner {
    for (final option in options) {
      if (option.id == winningOptionId) return option;
    }
    return null;
  }

  /// The same poll with [options] in place of its own.
  Poll withOptions(List<PollOption> options) => Poll(
    id: id,
    eventId: eventId,
    kind: kind,
    closesAt: closesAt,
    closedAt: closedAt,
    winningOptionId: winningOptionId,
    options: options,
  );

  @override
  bool operator ==(Object other) =>
      other is Poll &&
      other.id == id &&
      other.eventId == eventId &&
      other.kind == kind &&
      other.closesAt == closesAt &&
      other.closedAt == closedAt &&
      other.winningOptionId == winningOptionId &&
      listEquals(other.options, options);

  @override
  int get hashCode => Object.hash(
    id,
    eventId,
    kind,
    closesAt,
    closedAt,
    winningOptionId,
    Object.hashAll(options),
  );

  @override
  String toString() =>
      'Poll(id: $id, kind: $kind, closesAt: $closesAt, closedAt: $closedAt, '
      'options: $options)';
}

/// One choice of a poll and who voted for it.
@immutable
class PollOption {
  PollOption({
    required this.id,
    required this.position,
    required this.choice,
    required List<PollVote> votes,
  }) : votes = List.unmodifiable(votes);

  factory PollOption.fromJson(PollKind kind, Map<String, dynamic> json) =>
      PollOption(
        id: json['id'] as String,
        position: json['position'] as int,
        choice: PollChoice.fromJson(kind, json),
        votes: [
          for (final vote in json['poll_votes'] as List<dynamic>)
            PollVote.fromJson(vote as Map<String, dynamic>),
        ],
      );

  final String id;

  /// 1 for the first option the organizer added, and so on.
  final int position;
  final PollChoice choice;
  final List<PollVote> votes;

  /// The vote of [userId] for this option, if any.
  PollVote? voteOf(String userId) {
    for (final vote in votes) {
      if (vote.userId == userId) return vote;
    }
    return null;
  }

  /// The same option with [votes] in place of its own.
  PollOption withVotes(List<PollVote> votes) =>
      PollOption(id: id, position: position, choice: choice, votes: votes);

  @override
  bool operator ==(Object other) =>
      other is PollOption &&
      other.id == id &&
      other.position == position &&
      other.choice == choice &&
      listEquals(other.votes, votes);

  @override
  int get hashCode => Object.hash(id, position, choice, Object.hashAll(votes));

  @override
  String toString() =>
      'PollOption(id: $id, position: $position, choice: $choice, '
      'votes: ${votes.length})';
}

/// A member's vote for an option: a row of `poll_votes`.
@immutable
class PollVote {
  const PollVote({required this.id, required this.userId});

  factory PollVote.fromJson(Map<String, dynamic> json) =>
      PollVote(id: json['id'] as String, userId: json['user_id'] as String);

  final String id;
  final String userId;

  @override
  bool operator ==(Object other) =>
      other is PollVote && other.id == id && other.userId == userId;

  @override
  int get hashCode => Object.hash(id, userId);

  @override
  String toString() => 'PollVote(id: $id, userId: $userId)';
}
