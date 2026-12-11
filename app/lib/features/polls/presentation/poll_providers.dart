import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rumbo/features/auth/presentation/auth_state_provider.dart';
import 'package:rumbo/features/events/presentation/event_providers.dart';
import 'package:rumbo/features/polls/data/polls_repository.dart';
import 'package:rumbo/features/polls/domain/poll.dart';
import 'package:rumbo/features/polls/domain/poll_failure.dart';
import 'package:rumbo/features/polls/domain/poll_kind.dart';
import 'package:rumbo/features/polls/domain/poll_merge.dart';
import 'package:rumbo/features/polls/domain/polls_change.dart';

/// The polls of an event, kept up to date in real time, and the operations
/// that change them: the user's votes and, for the organizer, closing and
/// deleting.
final eventPollsProvider = AsyncNotifierProvider.autoDispose
    .family<EventPollsNotifier, List<Poll>, String>(EventPollsNotifier.new);

class EventPollsNotifier extends AsyncNotifier<List<Poll>> {
  EventPollsNotifier(this.eventId);

  final String eventId;

  /// How long the first load waits for the real-time subscription. Past it,
  /// the polls are loaded anyway: a late confirmation loads them again.
  static const subscribeTimeout = Duration(seconds: 5);

  /// The changes that arrive while the polls are being fetched, to apply on
  /// top of what the fetch returns. `null` when no fetch is running.
  List<PollsChange>? _queue;

  /// The reload that is running, if any, so that a second one can wait for
  /// it instead of fetching at the same time.
  Future<void>? _reloading;

  /// Subscribes first and loads after (ADR-0003): a change that happens in
  /// between then arrives through the subscription and is not lost.
  @override
  Future<List<Poll>> build() async {
    final repository = ref.watch(pollsRepositoryProvider);
    final queue = _queue = [];
    final subscribed = Completer<void>();
    final subscription = repository.watchPolls(eventId).listen((change) {
      if (change is PollsSubscribed && !subscribed.isCompleted) {
        subscribed.complete();
      } else {
        _onChange(change);
      }
    });
    // Past the timeout the wait ends as if the subscription had been
    // confirmed, so a confirmation that comes later counts as a new one, and
    // loads the polls again.
    final timeout = Timer(subscribeTimeout, () {
      if (!subscribed.isCompleted) subscribed.complete();
    });
    // Closes the channel when the screen no longer uses the polls, and also
    // before this method runs again after an invalidate.
    ref
      ..onDispose(subscription.cancel)
      ..onDispose(timeout.cancel);

    await subscribed.future;
    timeout.cancel();
    return _fetch(queue);
  }

  /// Loads the polls again without showing them as loading, and without
  /// closing the subscription. If it fails, the polls on screen stay: the
  /// next change, or pulling to refresh, tries again.
  Future<void> reload() {
    if (_queue case final queue?) {
      // A fetch is running: it fetches once more when it ends, so any
      // number of reloads asked meanwhile cost a single request.
      queue.add(const PollsChanged());
      return _reloading ?? Future.value();
    }
    return _reloading = _reload(_queue = []);
  }

  Future<void> _reload(List<PollsChange> queue) async {
    try {
      final polls = await _fetch(queue);
      if (ref.mounted) state = AsyncData(polls);
    } on PollFailure {
      // Kept as it was (see above).
    } finally {
      _reloading = null;
    }
  }

  /// Fetches the polls and applies the changes queued meanwhile, fetching
  /// again while any of them asks for it. No change can slip in between the
  /// end of the fetch and the caller setting the state: both happen in the
  /// same run of the event loop.
  Future<List<Poll>> _fetch(List<PollsChange> queue) async {
    try {
      while (true) {
        var polls = await ref.read(pollsRepositoryProvider).fetchPolls(eventId);
        var again = false;
        for (final change in queue) {
          final applied = _apply(polls, change);
          if (applied == null) {
            again = true;
          } else {
            polls = applied;
          }
        }
        queue.clear();
        if (!again) return polls;
      }
    } finally {
      // Only if no new build has started its own queue meanwhile.
      if (identical(_queue, queue)) _queue = null;
    }
  }

  /// Applies a change to the polls on screen, or queues it while a fetch is
  /// running.
  void _onChange(PollsChange change) {
    if (_queue case final queue?) {
      queue.add(change);
      return;
    }
    final polls = state.value;
    // Without polls (the first load failed) there is nothing to merge into,
    // but a reload may bring them.
    final applied = polls == null ? null : _apply(polls, change);
    if (applied == null) {
      unawaited(reload());
    } else if (!identical(applied, polls)) {
      state = AsyncData(applied);
    }
  }

  /// [polls] with [change] applied, or `null` if it can only be applied by
  /// loading the polls again.
  static List<Poll>? _apply(List<Poll> polls, PollsChange change) =>
      switch (change) {
        VoteAdded(:final optionId, :final vote) => withVoteAdded(
          polls,
          optionId: optionId,
          vote: vote,
        ),
        VoteRemoved(:final voteId) => withVoteRemoved(polls, voteId),
        PollRemoved(:final pollId) => withPollRemoved(polls, pollId),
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
    _onChange(VoteAdded(optionId: optionId, vote: saved));
  }

  /// Takes back the user's vote for an option. Throws a `PollFailure` if it
  /// cannot.
  Future<void> unvote(String optionId) async {
    final userId = ref.read(currentUserProvider)?.id;
    final vote = _option(optionId)?.voteOf(userId ?? '');
    if (vote == null) return;
    await ref.read(pollsRepositoryProvider).unvote(vote.id);
    if (!ref.mounted) return;
    _onChange(VoteRemoved(vote.id));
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
    _onChange(PollRemoved(pollId));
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
