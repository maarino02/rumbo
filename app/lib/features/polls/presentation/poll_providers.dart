import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rumbo/core/presentation/live_notifier.dart';
import 'package:rumbo/features/auth/presentation/auth_state_provider.dart';
import 'package:rumbo/features/events/presentation/event_providers.dart';
import 'package:rumbo/features/polls/data/polls_repository.dart';
import 'package:rumbo/features/polls/domain/poll.dart';
import 'package:rumbo/features/polls/domain/poll_kind.dart';
import 'package:rumbo/features/polls/domain/poll_merge.dart';
import 'package:rumbo/features/polls/domain/polls_change.dart';

/// The polls of an event, kept up to date in real time, and the operations
/// that change them: the user's votes and, for the organizer, closing and
/// deleting.
final eventPollsProvider = AsyncNotifierProvider.autoDispose
    .family<EventPollsNotifier, List<Poll>, String>(EventPollsNotifier.new);

class EventPollsNotifier extends LiveNotifier<List<Poll>, PollsChange> {
  EventPollsNotifier(this.eventId);

  final String eventId;

  static const subscribeTimeout = LiveNotifier.subscribeTimeout;

  @override
  Stream<PollsChange> watchChanges() =>
      ref.watch(pollsRepositoryProvider).watchPolls(eventId);

  @override
  Future<List<Poll>> fetch() =>
      ref.read(pollsRepositoryProvider).fetchPolls(eventId);

  @override
  bool isSubscribed(PollsChange change) => change is PollsSubscribed;

  @override
  List<Poll>? apply(List<Poll> data, PollsChange change) => switch (change) {
    VoteAdded(:final optionId, :final vote) => withVoteAdded(
      data,
      optionId: optionId,
      vote: vote,
    ),
    VoteRemoved(:final voteId) => withVoteRemoved(data, voteId),
    PollRemoved(:final pollId) => withPollRemoved(data, pollId),
    PollsSubscribed() || PollsChanged() => null,
  };

  /// Votes for an option and adds the saved vote to it, without waiting for
  /// the real-time notice: the user sees their vote even if Realtime is
  /// down. When the notice arrives, the vote is already there. Throws a
  /// `PollFailure` if it cannot; the polls are then left as they were.
  Future<void> vote(String optionId) async {
    final saved = await ref.read(pollsRepositoryProvider).vote(optionId);
    // The screen may have been closed while saving.
    if (!ref.mounted) return;
    onChange(VoteAdded(optionId: optionId, vote: saved));
  }

  /// Takes back the user's vote for an option. Throws a `PollFailure` if it
  /// cannot.
  Future<void> unvote(String optionId) async {
    final userId = ref.read(currentUserProvider)?.id;
    final vote = _option(optionId)?.voteOf(userId ?? '');
    if (vote == null) return;
    await ref.read(pollsRepositoryProvider).unvote(vote.id);
    if (!ref.mounted) return;
    onChange(VoteRemoved(vote.id));
  }

  /// Closes a poll now. The database applies its result to the event, so
  /// both are loaded again, without waiting for their real-time notices.
  /// Throws a `PollFailure` if it cannot.
  Future<void> closeNow(String pollId) async {
    await ref.read(pollsRepositoryProvider).closeNow(pollId);
    if (!ref.mounted) return;
    await Future.wait([
      ref.read(eventProvider(eventId).notifier).reload(),
      reload(),
    ]);
  }

  /// Deletes a poll with its votes and removes it from the list. The event
  /// does not change: a closed poll already applied its result, and an open
  /// one had not. Throws a `PollFailure` if it cannot.
  Future<void> deletePoll(String pollId) async {
    await ref.read(pollsRepositoryProvider).deletePoll(pollId);
    if (!ref.mounted) return;
    onChange(PollRemoved(pollId));
  }

  PollOption? _option(String optionId) {
    for (final poll in state.value ?? const <Poll>[]) {
      for (final option in poll.options) {
        if (option.id == optionId) return option;
      }
    }
    return null;
  }
}

/// Whether a poll of [kind] is still deciding: not closed yet. A poll whose
/// time is up but that the job has not closed counts, as its result is about
/// to be applied.
bool isDeciding(Iterable<Poll> polls, PollKind kind) =>
    polls.any((poll) => poll.kind == kind && !poll.isClosed);
