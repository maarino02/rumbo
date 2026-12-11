import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rumbo/features/auth/presentation/auth_state_provider.dart';
import 'package:rumbo/features/events/presentation/event_providers.dart';
import 'package:rumbo/features/polls/data/polls_repository.dart';
import 'package:rumbo/features/polls/domain/poll.dart';
import 'package:rumbo/features/polls/domain/poll_kind.dart';

/// The polls of an event, and the operations that change them: the user's
/// votes and, for the organizer, closing and deleting.
final eventPollsProvider = AsyncNotifierProvider.autoDispose
    .family<EventPollsNotifier, List<Poll>, String>(EventPollsNotifier.new);

class EventPollsNotifier extends AsyncNotifier<List<Poll>> {
  EventPollsNotifier(this.eventId);

  final String eventId;

  @override
  Future<List<Poll>> build() =>
      ref.watch(pollsRepositoryProvider).fetchPolls(eventId);

  /// Votes for an option and adds the saved vote to it, without fetching the
  /// polls again. Throws a `PollFailure` if it cannot; the polls are then
  /// left as they were.
  Future<void> vote(String optionId) async {
    final saved = await ref.read(pollsRepositoryProvider).vote(optionId);
    // The screen may have been closed while saving.
    if (!ref.mounted) return;
    _updateOption(optionId, (option) => [...option.votes, saved]);
  }

  /// Takes back the user's vote for an option. Throws a `PollFailure` if it
  /// cannot.
  Future<void> unvote(String optionId) async {
    final userId = ref.read(currentUserProvider)?.id;
    final vote = _option(optionId)?.voteOf(userId ?? '');
    if (vote == null) return;
    await ref.read(pollsRepositoryProvider).unvote(vote.id);
    if (!ref.mounted) return;
    _updateOption(
      optionId,
      (option) => [
        for (final v in option.votes)
          if (v.id != vote.id) v,
      ],
    );
  }

  /// Closes a poll now. The database applies its result to the event, so
  /// both are fetched again. Throws a `PollFailure` if it cannot.
  Future<void> closeNow(String pollId) async {
    await ref.read(pollsRepositoryProvider).closeNow(pollId);
    if (!ref.mounted) return;
    ref
      ..invalidateSelf()
      ..invalidate(eventProvider(eventId));
  }

  /// Deletes a poll with its votes and removes it from the list. The event
  /// does not change: a closed poll already applied its result, and an open
  /// one had not. Throws a `PollFailure` if it cannot.
  Future<void> deletePoll(String pollId) async {
    await ref.read(pollsRepositoryProvider).deletePoll(pollId);
    if (!ref.mounted) return;
    state = AsyncData([
      for (final poll in state.requireValue)
        if (poll.id != pollId) poll,
    ]);
  }

  PollOption? _option(String optionId) {
    for (final poll in state.requireValue) {
      for (final option in poll.options) {
        if (option.id == optionId) return option;
      }
    }
    return null;
  }

  /// Replaces the votes of one option with what [votes] returns for it.
  void _updateOption(
    String optionId,
    List<PollVote> Function(PollOption option) votes,
  ) {
    state = AsyncData([
      for (final poll in state.requireValue)
        poll.withOptions([
          for (final option in poll.options)
            option.id == optionId ? option.withVotes(votes(option)) : option,
        ]),
    ]);
  }
}

/// Whether a poll of [kind] is still deciding: not closed yet. A poll whose
/// time is up but that the job has not closed counts, as its result is about
/// to be applied.
bool isDeciding(Iterable<Poll> polls, PollKind kind) =>
    polls.any((poll) => poll.kind == kind && !poll.isClosed);
