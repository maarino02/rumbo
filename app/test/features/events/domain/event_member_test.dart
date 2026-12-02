import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/features/events/domain/event_member.dart';
import 'package:rumbo/features/events/domain/member_role.dart';
import 'package:rumbo/features/events/domain/rsvp.dart';
import 'package:rumbo/features/profile/domain/profile.dart';

const _row = {
  'id': 'member-1',
  'role': 'attendee',
  'rsvp': 'not_going',
  'joined_at': '2026-12-02T10:00:00+00:00',
  'profile': {
    'id': 'user-2',
    'display_name': 'Luis',
    'avatar_path': 'user-2/avatar',
    'updated_at': '2026-12-01T09:00:00+00:00',
  },
};

/// The row with some columns changed.
Map<String, dynamic> _rowWith(Map<String, Object?> changes) => {
  ..._row,
  ...changes,
};

void main() {
  test('reads a member with the embedded profile', () {
    expect(
      EventMember.fromJson(_row),
      EventMember(
        id: 'member-1',
        role: MemberRole.attendee,
        rsvp: Rsvp.notGoing,
        joinedAt: DateTime.utc(2026, 12, 2, 10),
        profile: Profile(
          id: 'user-2',
          displayName: 'Luis',
          avatarPath: 'user-2/avatar',
          updatedAt: DateTime.utc(2026, 12, 1, 9),
        ),
      ),
    );
  });

  test('the user id is the id of the profile', () {
    expect(EventMember.fromJson(_row).userId, 'user-2');
  });

  test('a member who has not answered has no rsvp', () {
    expect(EventMember.fromJson(_rowWith({'rsvp': null})).rsvp, isNull);
  });

  test('reads every role and answer the database allows', () {
    expect(MemberRole.fromDb('organizer'), MemberRole.organizer);
    expect(MemberRole.fromDb('attendee'), MemberRole.attendee);
    expect(Rsvp.fromDb('going'), Rsvp.going);
    expect(Rsvp.fromDb('not_going'), Rsvp.notGoing);
    expect(Rsvp.fromDb('maybe'), Rsvp.maybe);
  });

  test('fails on a role or an answer the app does not know', () {
    expect(
      () => EventMember.fromJson(_rowWith({'role': 'admin'})),
      throwsFormatException,
    );
    expect(
      () => EventMember.fromJson(_rowWith({'rsvp': 'yes'})),
      throwsFormatException,
    );
  });
}
