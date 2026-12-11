import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/features/polls/data/polls_repository.dart';
import 'package:rumbo/features/polls/domain/poll.dart';
import 'package:rumbo/features/polls/domain/poll_choice.dart';
import 'package:rumbo/features/polls/domain/poll_failure.dart';
import 'package:rumbo/features/polls/domain/poll_kind.dart';
import 'package:rumbo/features/polls/domain/polls_change.dart';

import 'fake_auth_repository.dart';

/// A date poll of `event-1` with two options, open until 2099: the first one
/// voted by `user-2`.
Poll testDatePoll({
  String id = 'poll-1',
  DateTime? closesAt,
  DateTime? closedAt,
  String? winningOptionId,
  List<PollVote> firstVotes = const [PollVote(id: 'vote-1', userId: 'user-2')],
}) => Poll(
  id: id,
  eventId: 'event-1',
  kind: PollKind.date,
  closesAt: closesAt ?? DateTime.utc(2099, 1, 10, 19),
  closedAt: closedAt,
  winningOptionId: winningOptionId,
  options: [
    PollOption(
      id: '$id-option-1',
      position: 1,
      choice: DateChoice(
        startsAt: DateTime.utc(2099, 1, 15, 19),
        endsAt: DateTime.utc(2099, 1, 15, 21),
      ),
      votes: firstVotes,
    ),
    PollOption(
      id: '$id-option-2',
      position: 2,
      choice: DateChoice(
        startsAt: DateTime.utc(2099, 1, 16, 19),
        endsAt: DateTime.utc(2099, 1, 16, 21),
      ),
      votes: const [],
    ),
  ],
);

/// An in-memory [PollsRepository]: the polls of each event and the votes of
/// the signed-in user ([testUser]).
class FakePollsRepository extends Fake implements PollsRepository {
  /// The polls of each event, by event id. Votes change them in place.
  final polls = <String, List<Poll>>{};

  /// When set, the next calls throw it.
  PollFailure? failure;

  /// When set, votes wait for it, to see the option while saving.
  Completer<void>? pending;

  /// When set, reading the polls waits for it, to see the screens loading.
  Completer<void>? fetchPending;

  /// How many times the polls were read.
  int fetches = 0;

  /// Subscriptions opened, polls read and subscriptions closed, in order:
  /// `watch`, `fetch` and `cancel`.
  final calls = <String>[];

  /// Whether a new subscription confirms itself at once, as the server
  /// usually does. When false, the test sends [PollsSubscribed] with [emit].
  bool autoSubscribe = true;

  final _subscriptions = <StreamController<PollsChange>>[];

  /// How many subscriptions are open.
  int get subscriptions => _subscriptions.length;

  @override
  Stream<PollsChange> watchPolls(String eventId) {
    late final StreamController<PollsChange> controller;
    controller = StreamController(
      onListen: () {
        calls.add('watch');
        _subscriptions.add(controller);
        if (autoSubscribe) controller.add(const PollsSubscribed());
      },
      onCancel: () {
        calls.add('cancel');
        _subscriptions.remove(controller);
      },
    );
    return controller.stream;
  }

  /// Sends [change] to every open subscription, as Realtime would. It does
  /// not change [polls]: change them first if the test needs it.
  void emit(PollsChange change) {
    for (final subscription in _subscriptions) {
      subscription.add(change);
    }
  }

  /// The arguments of every [createPoll], in order.
  final created =
      <
        ({
          String eventId,
          PollKind kind,
          DateTime closesAt,
          List<PollChoice> choices,
        })
      >[];

  var _nextVote = 0;

  @override
  Future<List<Poll>> fetchPolls(String eventId) async {
    fetches++;
    calls.add('fetch');
    await fetchPending?.future;
    if (failure case final failure?) throw failure;
    return [...?polls[eventId]];
  }

  @override
  Future<String> createPoll({
    required String eventId,
    required PollKind kind,
    required DateTime closesAt,
    required List<PollChoice> choices,
  }) async {
    await pending?.future;
    if (failure case final failure?) throw failure;
    created.add((
      eventId: eventId,
      kind: kind,
      closesAt: closesAt,
      choices: choices,
    ));
    final id = 'created-${created.length}';
    // Saved as the database would, so the event screen shows it.
    polls[eventId] = [
      ...?polls[eventId],
      Poll(
        id: id,
        eventId: eventId,
        kind: kind,
        closesAt: closesAt.toUtc(),
        options: [
          for (final (index, choice) in choices.indexed)
            PollOption(
              id: '$id-option-${index + 1}',
              position: index + 1,
              choice: choice,
              votes: const [],
            ),
        ],
      ),
    ];
    return id;
  }

  /// The ids of the polls closed with [closeNow] and deleted with
  /// [deletePoll], in order.
  final closed = <String>[];
  final deleted = <String>[];

  /// Closes the poll as the database would: the option with most votes wins
  /// (the first one on a tie, enough for these tests); none if nobody voted.
  @override
  Future<void> closeNow(String pollId) async {
    if (failure case final failure?) throw failure;
    closed.add(pollId);
    for (final MapEntry(:key, :value) in polls.entries) {
      polls[key] = [
        for (final poll in value)
          if (poll.id != pollId) poll else _closed(poll),
      ];
    }
  }

  static Poll _closed(Poll poll) {
    PollOption? winner;
    for (final option in poll.options) {
      if (option.votes.isNotEmpty &&
          option.votes.length > (winner?.votes.length ?? 0)) {
        winner = option;
      }
    }
    return Poll(
      id: poll.id,
      eventId: poll.eventId,
      kind: poll.kind,
      closesAt: poll.closesAt,
      closedAt: DateTime.utc(2099),
      winningOptionId: winner?.id,
      options: poll.options,
    );
  }

  @override
  Future<void> deletePoll(String pollId) async {
    if (failure case final failure?) throw failure;
    deleted.add(pollId);
    for (final MapEntry(:key, :value) in polls.entries) {
      polls[key] = [
        for (final poll in value)
          if (poll.id != pollId) poll,
      ];
    }
  }

  @override
  Future<PollVote> vote(String optionId) async {
    await pending?.future;
    if (failure case final failure?) throw failure;
    final vote = PollVote(id: 'new-vote-${_nextVote++}', userId: testUser.id);
    _changeVotes(optionId, (votes) => [...votes, vote]);
    return vote;
  }

  @override
  Future<void> unvote(String voteId) async {
    await pending?.future;
    if (failure case final failure?) throw failure;
    for (final options in polls.values.expand((p) => p).map((p) => p.options)) {
      for (final option in options) {
        if (option.votes.any((v) => v.id == voteId)) {
          _changeVotes(
            option.id,
            (votes) => [
              for (final v in votes)
                if (v.id != voteId) v,
            ],
          );
          return;
        }
      }
    }
    throw PollFailure.closed;
  }

  void _changeVotes(
    String optionId,
    List<PollVote> Function(List<PollVote> votes) change,
  ) {
    for (final MapEntry(:key, :value) in polls.entries) {
      polls[key] = [
        for (final poll in value)
          poll.withOptions([
            for (final option in poll.options)
              option.id == optionId
                  ? option.withVotes(change(option.votes))
                  : option,
          ]),
      ];
    }
  }
}
