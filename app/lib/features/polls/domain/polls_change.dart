import 'package:flutter/foundation.dart';
import 'package:rumbo/features/polls/domain/poll.dart';

/// Something that happened to the polls of an event, as the real-time
/// subscription reports it.
///
/// `sealed`: these are all the cases, so a `switch` over a change must handle
/// each of them, and the analyzer says so if one is missing.
@immutable
sealed class PollsChange {
  const PollsChange();
}

/// The subscription is ready, for the first time or after the connection
/// came back. Changes may have been missed before it, so the polls must be
/// loaded again.
final class PollsSubscribed extends PollsChange {
  const PollsSubscribed();

  @override
  bool operator ==(Object other) => other is PollsSubscribed;

  @override
  int get hashCode => (PollsSubscribed).hashCode;

  @override
  String toString() => 'PollsSubscribed()';
}

/// A poll of the event was created or changed (closed, for example). Its
/// options are not in the notice, so the polls must be loaded again.
final class PollsChanged extends PollsChange {
  const PollsChanged();

  @override
  bool operator ==(Object other) => other is PollsChanged;

  @override
  int get hashCode => (PollsChanged).hashCode;

  @override
  String toString() => 'PollsChanged()';
}

/// A member voted for an option of the event.
final class VoteAdded extends PollsChange {
  const VoteAdded({required this.optionId, required this.vote});

  final String optionId;
  final PollVote vote;

  @override
  bool operator ==(Object other) =>
      other is VoteAdded && other.optionId == optionId && other.vote == vote;

  @override
  int get hashCode => Object.hash(optionId, vote);

  @override
  String toString() => 'VoteAdded(optionId: $optionId, vote: $vote)';
}

/// A vote was taken back. Deletes cannot be filtered by event, so it may
/// belong to another event: only its id is known.
final class VoteRemoved extends PollsChange {
  const VoteRemoved(this.voteId);

  final String voteId;

  @override
  bool operator ==(Object other) =>
      other is VoteRemoved && other.voteId == voteId;

  @override
  int get hashCode => voteId.hashCode;

  @override
  String toString() => 'VoteRemoved($voteId)';
}

/// A poll was deleted. As with votes, it may belong to another event.
final class PollRemoved extends PollsChange {
  const PollRemoved(this.pollId);

  final String pollId;

  @override
  bool operator ==(Object other) =>
      other is PollRemoved && other.pollId == pollId;

  @override
  int get hashCode => pollId.hashCode;

  @override
  String toString() => 'PollRemoved($pollId)';
}
