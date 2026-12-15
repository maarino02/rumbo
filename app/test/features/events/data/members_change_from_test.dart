import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/features/events/data/events_repository.dart';
import 'package:rumbo/features/events/domain/members_change.dart';
import 'package:rumbo/features/events/domain/rsvp.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  group('membersChangeFrom', () {
    /// What a notice on `event_members` is translated to.
    MembersChange changeFrom(
      PostgresChangeEvent event, {
      Map<String, dynamic> newRecord = const {},
      Map<String, dynamic> oldRecord = const {},
    }) => EventsRepository.membersChangeFrom(
      PostgresChangePayload(
        schema: 'public',
        table: 'event_members',
        commitTimestamp: DateTime.utc(2027),
        eventType: event,
        newRecord: newRecord,
        oldRecord: oldRecord,
        errors: null,
      ),
    );

    test('someone who joined means loading the members again', () {
      expect(
        changeFrom(
          PostgresChangeEvent.insert,
          newRecord: {'id': 'member-3', 'user_id': 'user-3', 'rsvp': null},
        ),
        const MembersChanged(),
      );
    });

    test('an update carries the answer, also when there is none', () {
      expect(
        changeFrom(
          PostgresChangeEvent.update,
          newRecord: {'id': 'member-2', 'rsvp': 'not_going'},
        ),
        const RsvpChanged('member-2', Rsvp.notGoing),
      );
      expect(
        changeFrom(
          PostgresChangeEvent.update,
          newRecord: {'id': 'member-2', 'rsvp': null},
        ),
        const RsvpChanged('member-2', null),
      );
    });

    test('a delete only says which row', () {
      expect(
        changeFrom(PostgresChangeEvent.delete, oldRecord: {'id': 'member-2'}),
        const MemberRemoved('member-2'),
      );
    });

    test('what it cannot read means loading the members again', () {
      for (final newRecord in <Map<String, dynamic>>[
        {},
        {'id': 'member-2'},
        {'id': 9, 'rsvp': 'going'},
        {'id': 'member-2', 'rsvp': 'an answer of a newer version'},
      ]) {
        expect(
          changeFrom(PostgresChangeEvent.update, newRecord: newRecord),
          const MembersChanged(),
          reason: '$newRecord',
        );
      }
      expect(changeFrom(PostgresChangeEvent.delete), const MembersChanged());
    });
  });
}
