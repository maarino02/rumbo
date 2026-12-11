import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/features/polls/data/polls_repository.dart';
import 'package:rumbo/features/polls/domain/poll.dart';
import 'package:rumbo/features/polls/domain/polls_change.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _eventId = 'eeeeeeee-0000-0000-0000-000000000001';

void main() {
  group('pollsChangeFrom', () {
    /// A notice as the SDK builds it from what the server sends.
    PostgresChangePayload notice(
      String table,
      PostgresChangeEvent event, {
      Map<String, dynamic> newRecord = const {},
      Map<String, dynamic> oldRecord = const {},
    }) => PostgresChangePayload(
      schema: 'public',
      table: table,
      commitTimestamp: DateTime.utc(2027),
      eventType: event,
      newRecord: newRecord,
      oldRecord: oldRecord,
      errors: null,
    );

    test('a new vote is added to its option', () {
      final change = PollsRepository.pollsChangeFrom(
        notice(
          'poll_votes',
          PostgresChangeEvent.insert,
          newRecord: {
            'id': 'vote-9',
            'option_id': 'option-1',
            'user_id': 'user-3',
            'event_id': _eventId,
            'created_at': '2027-01-01T10:00:00+00:00',
          },
        ),
      );

      expect(
        change,
        const VoteAdded(
          optionId: 'option-1',
          vote: PollVote(id: 'vote-9', userId: 'user-3'),
        ),
      );
    });

    test('a deleted vote or poll carries only its id', () {
      expect(
        PollsRepository.pollsChangeFrom(
          notice(
            'poll_votes',
            PostgresChangeEvent.delete,
            oldRecord: {'id': 'vote-9'},
          ),
        ),
        const VoteRemoved('vote-9'),
      );
      expect(
        PollsRepository.pollsChangeFrom(
          notice('polls', PostgresChangeEvent.delete, oldRecord: {'id': 'p-1'}),
        ),
        const PollRemoved('p-1'),
      );
    });

    test('a new or changed poll means loading the polls again', () {
      for (final event in [
        PostgresChangeEvent.insert,
        PostgresChangeEvent.update,
      ]) {
        expect(
          PollsRepository.pollsChangeFrom(
            notice('polls', event, newRecord: {'id': 'p-1'}),
          ),
          const PollsChanged(),
          reason: '$event',
        );
      }
    });

    test('a notice it cannot read means loading the polls again', () {
      expect(
        PollsRepository.pollsChangeFrom(
          // user_id missing.
          notice(
            'poll_votes',
            PostgresChangeEvent.insert,
            newRecord: {'id': 'vote-9', 'option_id': 'option-1'},
          ),
        ),
        const PollsChanged(),
      );
      expect(
        PollsRepository.pollsChangeFrom(
          // user_id present but null.
          notice(
            'poll_votes',
            PostgresChangeEvent.insert,
            newRecord: {
              'id': 'vote-9',
              'option_id': 'option-1',
              'user_id': null,
            },
          ),
        ),
        const PollsChanged(),
      );
      expect(
        PollsRepository.pollsChangeFrom(
          // An id that is not a String.
          notice(
            'poll_votes',
            PostgresChangeEvent.delete,
            oldRecord: {'id': 9},
          ),
        ),
        const PollsChanged(),
      );
      expect(
        PollsRepository.pollsChangeFrom(
          notice('polls', PostgresChangeEvent.delete),
        ),
        const PollsChanged(),
      );
    });
  });
}
