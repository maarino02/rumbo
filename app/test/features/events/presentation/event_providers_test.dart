import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/features/auth/data/auth_repository.dart';
import 'package:rumbo/features/events/data/events_repository.dart';
import 'package:rumbo/features/events/domain/event_failure.dart';
import 'package:rumbo/features/events/domain/member_role.dart';
import 'package:rumbo/features/events/domain/rsvp.dart';
import 'package:rumbo/features/events/presentation/event_providers.dart';
import 'package:rumbo/features/profile/domain/profile.dart';

import '../../../helpers/fake_auth_repository.dart';
import '../../../helpers/fake_events_repository.dart';

final _luis = Profile(
  id: 'user-2',
  displayName: 'Luis',
  updatedAt: DateTime.utc(2026, 12, 2),
);

void main() {
  // The notifiers listen to the app's lifecycle, which needs the binding.
  TestWidgetsFlutterBinding.ensureInitialized();
  group('setMyRsvp', () {
    late FakeAuthRepository auth;
    late FakeEventsRepository events;
    late ProviderContainer container;

    setUp(() {
      auth = FakeAuthRepository(user: testUser);
      events = FakeEventsRepository([testEvent()]);
      events.members['event-1'] = [
        testMember(),
        testMember(
          id: 'member-2',
          profile: _luis,
          role: MemberRole.attendee,
          rsvp: null,
        ),
      ];
      container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(auth),
          eventsRepositoryProvider.overrideWithValue(events),
        ],
      );
      // autoDispose: without a listener the provider would be disposed
      // between the reads of the test.
      container.listen(eventMembersProvider('event-1'), (_, _) {});
    });
    tearDown(() {
      container.dispose();
      return auth.close();
    });

    test('replaces only the row of the user', () async {
      await container.read(eventMembersProvider('event-1').future);

      await container
          .read(eventMembersProvider('event-1').notifier)
          .setMyRsvp(Rsvp.maybe);

      final members = container.read(eventMembersProvider('event-1')).value!;
      expect([for (final m in members) m.rsvp], [Rsvp.maybe, null]);
    });

    test('leaves the list as it was when saving fails', () async {
      await container.read(eventMembersProvider('event-1').future);
      events.failure = EventFailure.network;

      await expectLater(
        container
            .read(eventMembersProvider('event-1').notifier)
            .setMyRsvp(Rsvp.maybe),
        throwsA(EventFailure.network),
      );

      final members = container.read(eventMembersProvider('event-1')).value!;
      expect([for (final m in members) m.rsvp], [Rsvp.going, null]);
    });
  });

  group('remove', () {
    test('removes the member from the event and the list', () async {
      final auth = FakeAuthRepository(user: testUser);
      final events = FakeEventsRepository([testEvent()]);
      events.members['event-1'] = [
        testMember(),
        testMember(id: 'member-2', profile: _luis, role: MemberRole.attendee),
      ];
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(auth),
          eventsRepositoryProvider.overrideWithValue(events),
        ],
      );
      addTearDown(() {
        container.dispose();
        return auth.close();
      });
      container.listen(eventMembersProvider('event-1'), (_, _) {});
      await container.read(eventMembersProvider('event-1').future);

      await container
          .read(eventMembersProvider('event-1').notifier)
          .remove('member-2');

      final members = container.read(eventMembersProvider('event-1')).value!;
      expect([for (final m in members) m.id], ['member-1']);
      expect(events.members['event-1']!.map((m) => m.id), ['member-1']);
    });
  });

  group('rsvpSummary', () {
    test('counts each answer, in singular and plural', () {
      expect(
        rsvpSummary([
          testMember(id: '1'),
          testMember(id: '2'),
          testMember(id: '3', rsvp: Rsvp.maybe),
          testMember(id: '4', rsvp: Rsvp.notGoing),
          testMember(id: '5', rsvp: null),
          testMember(id: '6', rsvp: null),
        ]),
        '2 van · 1 quizá · 1 no va · 2 sin responder',
      );
      expect(
        rsvpSummary([
          testMember(id: '1'),
          testMember(id: '2', rsvp: Rsvp.notGoing),
          testMember(id: '3', rsvp: Rsvp.notGoing),
        ]),
        '1 va · 2 no van',
      );
    });
  });
}
