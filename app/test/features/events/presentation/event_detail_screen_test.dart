import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/features/events/domain/event.dart';
import 'package:rumbo/features/events/domain/event_failure.dart';
import 'package:rumbo/features/events/domain/member_role.dart';
import 'package:rumbo/features/events/domain/place.dart';
import 'package:rumbo/features/events/domain/rsvp.dart';
import 'package:rumbo/features/events/presentation/event_detail_screen.dart';
import 'package:rumbo/features/events/presentation/event_failure_message.dart';
import 'package:rumbo/features/profile/domain/profile.dart';

import '../../../helpers/fake_auth_repository.dart';
import '../../../helpers/fake_events_repository.dart';

final _luis = Profile(
  id: 'user-2',
  displayName: 'Luis',
  updatedAt: DateTime.utc(2026, 12, 2),
);

final _cena = Event(
  id: 'event-1',
  organizerId: 'user-1',
  title: 'Cena',
  inviteCode: 'code',
  description: 'Trae postre',
  startsAt: DateTime.utc(2099, 1, 15, 19),
  endsAt: DateTime.utc(2099, 1, 15, 21),
  place: const Place(name: 'Casa de Ana'),
);

/// The segment of the answer buttons with [label].
Finder _answer(String label) => find.descendant(
  of: find.byType(SegmentedButton<Rsvp>),
  matching: find.text(label),
);

void main() {
  late FakeAuthRepository auth;
  late FakeEventsRepository events;

  setUp(() {
    auth = FakeAuthRepository(user: testUser);
    events = FakeEventsRepository([_cena]);
    // Ana organizes and is going; Luis has not answered.
    events.members['event-1'] = [
      testMember(),
      testMember(
        id: 'member-2',
        profile: _luis,
        role: MemberRole.attendee,
        rsvp: null,
      ),
    ];
  });
  tearDown(() => auth.close());

  Future<void> openEvent(WidgetTester tester, [String id = 'event-1']) =>
      pumpAppAt(tester, auth, events: events, location: '/events/$id');

  testWidgets('opens from the list on the home screen', (tester) async {
    await pumpAppAt(tester, auth, events: events);

    await tester.tap(find.text('Cena'));
    await tester.pumpAndSettle();

    expect(find.byType(EventDetailScreen), findsOneWidget);
    expect(currentLocation(tester).path, '/events/event-1');
  });

  testWidgets('shows the event and who is coming', (tester) async {
    await openEvent(tester);

    expect(find.text('Cena'), findsOneWidget);
    // 2099-01-15 is a Thursday; the time depends on the time zone.
    expect(find.textContaining('jue, 15 ene 2099'), findsOneWidget);
    expect(find.text('Casa de Ana'), findsOneWidget);
    expect(find.text('Trae postre'), findsOneWidget);
    expect(find.text('Organiza Ana'), findsOneWidget);
    expect(find.text('1 va · 1 sin responder'), findsOneWidget);
    expect(find.text('Organizador · Va'), findsOneWidget);
    expect(find.text('Sin responder'), findsOneWidget);
  });

  testWidgets('changing the answer updates the members', (tester) async {
    await openEvent(tester);

    await tester.tap(_answer('Quizá'));
    await tester.pumpAndSettle();

    expect(find.text('1 quizá · 1 sin responder'), findsOneWidget);
    expect(find.text('Organizador · Quizá'), findsOneWidget);
  });

  testWidgets('a failed answer is reported and not applied', (tester) async {
    await openEvent(tester);
    events.failure = EventFailure.network;

    await tester.tap(_answer('No voy'));
    await tester.pumpAndSettle();

    expect(
      find.text(eventFailureMessage(EventFailure.network)),
      findsOneWidget,
    );
    expect(find.text('1 va · 1 sin responder'), findsOneWidget);
  });

  testWidgets('an event the user cannot see is not found', (tester) async {
    await openEvent(tester, 'not-mine');

    expect(
      find.text('Esta quedada no existe o ya no tienes acceso.'),
      findsOneWidget,
    );

    await tester.tap(find.text('Volver al inicio'));
    await tester.pumpAndSettle();
    expect(currentLocation(tester).path, '/');
  });

  testWidgets('offers to retry when the event does not load', (tester) async {
    events.failure = EventFailure.network;
    await openEvent(tester);

    expect(find.text('No hemos podido cargar la quedada.'), findsOneWidget);

    events.failure = null;
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();

    expect(find.text('Organiza Ana'), findsOneWidget);
  });
}
