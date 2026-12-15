import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/features/places/domain/place.dart';
import 'package:rumbo/features/polls/domain/poll.dart';
import 'package:rumbo/features/polls/domain/poll_choice.dart';
import 'package:rumbo/features/polls/domain/poll_kind.dart';

/// A date poll as PostgREST returns it, options out of order.
Map<String, dynamic> _datePollRow({String? closedAt, String? winner}) => {
  'id': 'poll-1',
  'event_id': 'event-1',
  'kind': 'date',
  'closes_at': '2027-01-10T19:00:00+00:00',
  'closed_at': closedAt,
  'winning_option_id': winner,
  'poll_options': [
    {
      'id': 'option-2',
      'position': 2,
      'starts_at': '2027-01-16T19:00:00+00:00',
      'ends_at': '2027-01-16T21:00:00+00:00',
      'open_ended': false,
      'place_name': null,
      'place_lat': null,
      'place_lng': null,
      'poll_votes': <Object>[],
    },
    {
      'id': 'option-1',
      'position': 1,
      'starts_at': '2027-01-15T19:00:00+00:00',
      'ends_at': '2027-01-15T21:00:00+00:00',
      'open_ended': false,
      'place_name': null,
      'place_lat': null,
      'place_lng': null,
      'poll_votes': [
        {'id': 'vote-1', 'user_id': 'user-1'},
        {'id': 'vote-2', 'user_id': 'user-2'},
      ],
    },
  ],
};

void main() {
  group('Poll.fromJson', () {
    test('reads a date poll with its options in order and their votes', () {
      final poll = Poll.fromJson(_datePollRow());

      expect(poll.id, 'poll-1');
      expect(poll.eventId, 'event-1');
      expect(poll.kind, PollKind.date);
      expect(poll.closesAt, DateTime.utc(2027, 1, 10, 19));
      expect(poll.closedAt, isNull);
      expect(poll.options.map((o) => o.id), ['option-1', 'option-2']);
      expect(
        poll.options.first.choice,
        DateChoice(
          startsAt: DateTime.utc(2027, 1, 15, 19),
          endsAt: DateTime.utc(2027, 1, 15, 21),
        ),
      );
      expect(poll.options.first.votes, const [
        PollVote(id: 'vote-1', userId: 'user-1'),
        PollVote(id: 'vote-2', userId: 'user-2'),
      ]);
    });

    test('reads a place poll: a point with a name, or a name alone', () {
      final poll = Poll.fromJson(const {
        'id': 'poll-2',
        'event_id': 'event-1',
        'kind': 'place',
        'closes_at': '2027-01-10T19:00:00+00:00',
        'closed_at': null,
        'winning_option_id': null,
        'poll_options': [
          {
            'id': 'option-1',
            'position': 1,
            'starts_at': null,
            'ends_at': null,
            'open_ended': false,
            'place_name': 'Plaza Mayor',
            // A whole number arrives as an int.
            'place_lat': 40,
            'place_lng': -3.7074,
            'poll_votes': <Object>[],
          },
          {
            'id': 'option-2',
            'position': 2,
            'starts_at': null,
            'ends_at': null,
            'open_ended': false,
            'place_name': 'Casa de Ana',
            'place_lat': null,
            'place_lng': null,
            'poll_votes': <Object>[],
          },
        ],
      });

      expect(poll.kind, PollKind.place);
      expect(poll.options.map((o) => o.choice), const [
        PlaceChoice(
          Place(name: 'Plaza Mayor', latitude: 40, longitude: -3.7074),
        ),
        PlaceChoice(Place(name: 'Casa de Ana')),
      ]);
    });

    test('reads the result of a closed poll', () {
      final poll = Poll.fromJson(
        _datePollRow(closedAt: '2027-01-10T19:00:30+00:00', winner: 'option-1'),
      );

      expect(poll.isClosed, isTrue);
      expect(poll.winner?.id, 'option-1');
    });

    test('a closed poll without votes has no winner', () {
      final poll = Poll.fromJson(
        _datePollRow(closedAt: '2027-01-10T19:00:30+00:00'),
      );

      expect(poll.winner, isNull);
    });

    test('an unknown kind is a FormatException', () {
      expect(
        () => Poll.fromJson({..._datePollRow(), 'kind': 'time'}),
        throwsFormatException,
      );
    });
  });

  group('isOpenAt', () {
    final poll = Poll.fromJson(_datePollRow());

    test('is open until its closing time', () {
      expect(poll.isOpenAt(DateTime.utc(2027, 1, 10, 18, 59)), isTrue);
      expect(poll.isOpenAt(DateTime.utc(2027, 1, 10, 19)), isFalse);
    });

    test('a closed poll is not open, whatever the time', () {
      final closed = Poll.fromJson(
        _datePollRow(closedAt: '2027-01-09T12:00:00+00:00'),
      );

      expect(closed.isOpenAt(DateTime.utc(2027, 1, 9, 13)), isFalse);
    });
  });

  test('voteOf finds the vote of a user', () {
    final option = Poll.fromJson(_datePollRow()).options.first;

    expect(option.voteOf('user-2')?.id, 'vote-2');
    expect(option.voteOf('user-3'), isNull);
  });

  test('withOptions and withVotes return changed copies', () {
    final poll = Poll.fromJson(_datePollRow());
    final first = poll.options.first;
    final changed = poll.withOptions([
      first.withVotes(const []),
      poll.options.last,
    ]);

    expect(changed.options.first.votes, isEmpty);
    expect(poll.options.first.votes, hasLength(2));
    expect(changed, isNot(poll));
    expect(changed.withOptions(poll.options), poll);
  });

  group('PollChoice.toJson', () {
    test('a date is sent in UTC', () {
      final choice = DateChoice(
        startsAt: DateTime.utc(2027, 1, 15, 19).toLocal(),
        endsAt: DateTime.utc(2027, 1, 15, 21).toLocal(),
      );

      expect(choice.toJson(), {
        'starts_at': '2027-01-15T19:00:00.000Z',
        'ends_at': '2027-01-15T21:00:00.000Z',
        'open_ended': false,
      });
      expect(choice.kind, PollKind.date);
    });

    test('a date without an end time is read, sent and compared as such', () {
      final json = {
        'starts_at': '2027-01-15T19:00:00.000Z',
        'ends_at': '2027-01-16T03:00:00.000Z',
        'open_ended': true,
      };
      final choice = PollChoice.fromJson(PollKind.date, json);

      expect((choice as DateChoice).openEnded, isTrue);
      expect(choice.toJson(), json);
      expect(
        choice,
        isNot(DateChoice(startsAt: choice.startsAt, endsAt: choice.endsAt)),
      );
    });

    test('a place is sent as its three columns', () {
      const choice = PlaceChoice(Place(name: 'Casa de Ana'));

      expect(choice.toJson(), {
        'place_name': 'Casa de Ana',
        'place_lat': null,
        'place_lng': null,
      });
      expect(choice.kind, PollKind.place);
    });
  });
}
