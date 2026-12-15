import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/features/events/domain/event_failure.dart';
import 'package:rumbo/features/events/presentation/event_detail_screen.dart';
import 'package:rumbo/features/events/presentation/event_failure_message.dart';
import 'package:rumbo/features/events/presentation/invite_screen.dart';

import '../../../helpers/fake_auth_repository.dart';
import '../../../helpers/fake_events_repository.dart';

const _invalid =
    'Este enlace ya no es válido. Puede que lo hayan cambiado: pide uno '
    'nuevo a quien te invitó.';

void main() {
  late FakeAuthRepository auth;
  late FakeEventsRepository events;

  setUp(() {
    events = FakeEventsRepository();
    // Luis's event, which "abc" invites to.
    events.invites['abc'] = testEvent(id: 'event-2', organizerId: 'user-2');
  });
  tearDown(() => auth.close());

  Future<void> open(WidgetTester tester, String location) =>
      pumpAppAt(tester, auth, events: events, location: location);

  group('signed out', () {
    setUp(() => auth = FakeAuthRepository());

    testWidgets('stays on the invitation instead of going to sign-in', (
      tester,
    ) async {
      await open(tester, '/invite/?code=abc');

      expect(find.byType(InviteScreen), findsOneWidget);
      expect(find.text('Te han invitado a una quedada en Rumbo'), findsOne);
      // Nothing about the event: the preview needs a session.
      expect(find.text('Cena'), findsNothing);
      // Only offered in the browser of a phone, not in a test.
      expect(find.text('Abrir en la app'), findsNothing);
    });

    testWidgets('signing in comes back to the invitation', (tester) async {
      await open(tester, '/invite?code=abc');

      await tester.tap(find.text('Iniciar sesión'));
      await tester.pumpAndSettle();
      expect(
        currentLocation(tester).queryParameters['from'],
        '/invite?code=abc',
      );

      auth.emit(testUser);
      await tester.pumpAndSettle();

      expect(currentLocation(tester).toString(), '/invite?code=abc');
      expect(find.text('Cena'), findsOneWidget);
    });

    testWidgets('creating an account also remembers it', (tester) async {
      await open(tester, '/invite?code=abc');

      await tester.tap(find.text('Crear cuenta'));
      await tester.pumpAndSettle();

      expect(currentLocation(tester).path, '/register');
      expect(
        currentLocation(tester).queryParameters['from'],
        '/invite?code=abc',
      );
    });
  });

  group('signed in', () {
    setUp(() => auth = FakeAuthRepository(user: testUser));

    testWidgets('joins the event and opens it', (tester) async {
      await open(tester, '/invite/?code=abc');

      expect(find.text('Cena'), findsOneWidget);
      expect(find.text('Organiza Luis'), findsOneWidget);
      await tester.tap(find.text('Unirme'));
      await tester.pumpAndSettle();

      expect(events.joined, ['abc']);
      expect(currentLocation(tester).path, '/events/event-2');
      expect(find.byType(EventDetailScreen), findsOneWidget);
      expect(find.text('Te has unido a la quedada'), findsOneWidget);

      // And it is in the list of events.
      await goTo(tester, '/');
      expect(find.text('Cena'), findsOneWidget);
    });

    testWidgets('an event without an end time shows only its start', (
      tester,
    ) async {
      events.invites['abc'] = testEvent(id: 'event-2', openEnded: true);
      await open(tester, '/invite?code=abc');

      expect(find.textContaining('· desde las '), findsOneWidget);
    });

    testWidgets('a member only opens the event', (tester) async {
      events.events = [events.invites['abc']!];
      await open(tester, '/invite?code=abc');

      expect(find.text('Ya estás en esta quedada.'), findsOneWidget);
      await tester.tap(find.text('Ver quedada'));
      await tester.pumpAndSettle();

      expect(currentLocation(tester).path, '/events/event-2');
      expect(find.text('Te has unido a la quedada'), findsNothing);
    });

    testWidgets('a code that leads nowhere', (tester) async {
      await open(tester, '/invite?code=changed');

      expect(find.text(_invalid), findsOneWidget);
      await tester.tap(find.text('Ir al inicio'));
      await tester.pumpAndSettle();
      expect(currentLocation(tester).path, '/');
    });

    testWidgets('a link without code', (tester) async {
      await open(tester, '/invite');

      expect(find.text(_invalid), findsOneWidget);
    });

    testWidgets('a failed join is reported and can be retried', (tester) async {
      await open(tester, '/invite?code=abc');
      events.failure = EventFailure.network;

      await tester.tap(find.text('Unirme'));
      await tester.pumpAndSettle();

      expect(
        find.text(eventFailureMessage(EventFailure.network)),
        findsOneWidget,
      );
      expect(find.byType(InviteScreen), findsOneWidget);
      events.failure = null;
      await tester.tap(find.text('Unirme'));
      await tester.pumpAndSettle();
      expect(currentLocation(tester).path, '/events/event-2');
    });
  });
}
