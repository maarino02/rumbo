import 'package:rumbo/features/polls/domain/poll.dart';

// Applying real-time changes to the polls on screen, merged by id. A change
// may arrive twice (the user's own vote comes back as a notice after it was
// saved), arrive for a poll the user does not see (deletes are not filtered
// by event), or arrive before the polls are loaded. So every function here is
// harmless when applied again, and returns the very same list when nothing
// changes: `identical(before, after)` tells the caller there is nothing to
// show.

/// [polls] with [vote] added to the option [optionId]. Unchanged if the vote
/// is already there or the option is not among [polls].
List<Poll> withVoteAdded(
  List<Poll> polls, {
  required String optionId,
  required PollVote vote,
}) {
  final option = _findOption(polls, optionId);
  if (option == null || option.votes.any((v) => v.id == vote.id)) {
    return polls;
  }
  return _replaceOption(polls, option.withVotes([...option.votes, vote]));
}

/// [polls] without the vote [voteId]. Unchanged if no option has it.
List<Poll> withVoteRemoved(List<Poll> polls, String voteId) {
  for (final poll in polls) {
    for (final option in poll.options) {
      if (option.votes.any((v) => v.id == voteId)) {
        return _replaceOption(
          polls,
          option.withVotes([
            for (final v in option.votes)
              if (v.id != voteId) v,
          ]),
        );
      }
    }
  }
  return polls;
}

/// [polls] without the poll [pollId]. Unchanged if it is not among them.
List<Poll> withPollRemoved(List<Poll> polls, String pollId) {
  if (!polls.any((poll) => poll.id == pollId)) return polls;
  return [
    for (final poll in polls)
      if (poll.id != pollId) poll,
  ];
}

PollOption? _findOption(List<Poll> polls, String optionId) {
  for (final poll in polls) {
    for (final option in poll.options) {
      if (option.id == optionId) return option;
    }
  }
  return null;
}

/// [polls] with [changed] in place of the option with its id.
List<Poll> _replaceOption(List<Poll> polls, PollOption changed) => [
  for (final poll in polls)
    poll.options.any((o) => o.id == changed.id)
        ? poll.withOptions([
            for (final option in poll.options)
              option.id == changed.id ? changed : option,
          ])
        : poll,
];
