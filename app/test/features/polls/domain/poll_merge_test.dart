import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/features/polls/domain/poll.dart';
import 'package:rumbo/features/polls/domain/poll_choice.dart';
import 'package:rumbo/features/polls/domain/poll_kind.dart';
import 'package:rumbo/features/polls/domain/poll_merge.dart';

PollOption _option(String id, int position, List<PollVote> votes) => PollOption(
  id: id,
  position: position,
  choice: DateChoice(
    startsAt: DateTime.utc(2027, 1, 14 + position, 19),
    endsAt: DateTime.utc(2027, 1, 14 + position, 21),
  ),
  votes: votes,
);

Poll _poll(String id, List<PollOption> options) => Poll(
  id: id,
  eventId: 'event-1',
  kind: PollKind.date,
  closesAt: DateTime.utc(2027, 1, 10),
  options: options,
);

/// Two polls: poll-1 with option-1 (Ana's vote) and option-2 (no votes),
/// poll-2 with option-3 (Ana's and Bea's votes).
List<Poll> _polls() => [
  _poll('poll-1', [
    _option('option-1', 1, const [PollVote(id: 'vote-1', userId: 'ana')]),
    _option('option-2', 2, const []),
  ]),
  _poll('poll-2', [
    _option('option-3', 1, const [
      PollVote(id: 'vote-2', userId: 'ana'),
      PollVote(id: 'vote-3', userId: 'bea'),
    ]),
  ]),
];

void main() {
  group('withVoteAdded', () {
    test('adds the vote to its option and leaves the rest as they were', () {
      final polls = _polls();
      const vote = PollVote(id: 'vote-9', userId: 'bea');

      final merged = withVoteAdded(polls, optionId: 'option-2', vote: vote);

      expect(merged[0].options[1].votes, const [vote]);
      expect(merged[0].options[0], polls[0].options[0]);
      expect(merged[1], same(polls[1]));
      // The original list is not changed.
      expect(polls[0].options[1].votes, isEmpty);
    });

    test('a vote that is already there changes nothing', () {
      final polls = _polls();

      final merged = withVoteAdded(
        polls,
        optionId: 'option-1',
        vote: const PollVote(id: 'vote-1', userId: 'ana'),
      );

      expect(merged, same(polls));
    });

    test('a vote for an option it does not have changes nothing', () {
      final polls = _polls();

      final merged = withVoteAdded(
        polls,
        optionId: 'option-of-another-event',
        vote: const PollVote(id: 'vote-9', userId: 'bea'),
      );

      expect(merged, same(polls));
    });
  });

  group('withVoteRemoved', () {
    test('removes the vote from its option and keeps the others', () {
      final polls = _polls();

      final merged = withVoteRemoved(polls, 'vote-2');

      expect(merged[1].options.single.votes, const [
        PollVote(id: 'vote-3', userId: 'bea'),
      ]);
      expect(merged[0], same(polls[0]));
    });

    test('removing it twice is the same as removing it once', () {
      final once = withVoteRemoved(_polls(), 'vote-2');

      expect(withVoteRemoved(once, 'vote-2'), same(once));
    });

    test(
      'a vote it does not have, maybe of another event, changes nothing',
      () {
        final polls = _polls();

        expect(withVoteRemoved(polls, 'vote-of-another-event'), same(polls));
      },
    );
  });

  group('withPollRemoved', () {
    test('removes the poll and keeps the order of the others', () {
      final polls = [
        ..._polls(),
        _poll('poll-3', [_option('option-4', 1, const [])]),
      ];

      final merged = withPollRemoved(polls, 'poll-2');

      expect(merged.map((poll) => poll.id), ['poll-1', 'poll-3']);
    });

    test('a poll it does not have changes nothing', () {
      final polls = _polls();

      expect(withPollRemoved(polls, 'poll-of-another-event'), same(polls));
    });
  });
}
