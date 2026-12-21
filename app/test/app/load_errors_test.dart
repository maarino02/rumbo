import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/core/clock_provider.dart';
import 'package:rumbo/features/events/domain/event_failure.dart';
import 'package:rumbo/features/events/presentation/edit_event_screen.dart';
import 'package:rumbo/features/events/presentation/event_detail_screen.dart';
import 'package:rumbo/features/locations/domain/location_failure.dart';
import 'package:rumbo/features/locations/presentation/live_map_screen.dart';
import 'package:rumbo/features/polls/domain/poll_failure.dart';
import 'package:rumbo/features/profile/domain/profile_failure.dart';
import 'package:rumbo/features/profile/presentation/profile_screen.dart';

import '../helpers/fake_auth_repository.dart';
import '../helpers/fake_events_repository.dart';
import '../helpers/fake_locations_repository.dart';
import '../helpers/fake_polls_repository.dart';
import '../helpers/fake_profile_repository.dart';

/// Riverpod loads again on its own what failed, for more than half a minute.
/// These tests look at each screen right after the first failure, before any
/// of that: `pumpAndSettle` would move the clock past all the attempts, and
/// hide a screen that shows a progress indicator meanwhile.
void main() {
  late FakeAuthRepository auth;
  late FakeEventsRepository events;
  late FakePollsRepository polls;
  late FakeLocationsRepository locations;
  late FakeProfileRepository profiles;

  final start = DateTime(2027, 1, 15, 20);

  setUp(() {
    auth = FakeAuthRepository(user: testUser);
    events = FakeEventsRepository([testEvent(startsAt: start)]);
    events.members['event-1'] = [testMember()];
    polls = FakePollsRepository();
    locations = FakeLocationsRepository();
    profiles = FakeProfileRepository();
  });
  tearDown(() => auth.close());

  /// Opens [location] and stops before the first new attempt, at 200 ms.
  Future<void> open(WidgetTester tester, String location) async {
    await pumpAppAt(
      tester,
      auth,
      events: events,
      polls: polls,
      locations: locations,
      profiles: profiles,
      location: location,
      overrides: [clockProvider.overrideWithValue(() => start)],
      settle: false,
    );
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
  }

  /// The button to try again of a screen. The one below it is also there
  /// until the transition ends, and may have failed too.
  Finder retryIn(Type screen) => find.descendant(
    of: find.byType(screen),
    matching: find.text('Reintentar'),
  );

  const gone = 'Esta quedada no existe o ya no tienes acceso.';

  testWidgets('my events', (tester) async {
    events.failure = EventFailure.network;
    await open(tester, '/');

    expect(find.text('Reintentar'), findsOneWidget);
  });

  testWidgets('an event', (tester) async {
    events.failure = EventFailure.network;
    await open(tester, '/events/event-1');

    expect(find.text('No hemos podido cargar la quedada.'), findsOneWidget);
  });

  testWidgets('an event that does not exist, asked only once', (tester) async {
    await open(tester, '/events/deleted');
    expect(find.text(gone), findsOneWidget);

    await tester.pump(const Duration(minutes: 2));
    expect(events.eventFetches, 1);
  });

  testWidgets('the members of an event', (tester) async {
    events.membersFailure = EventFailure.network;
    await open(tester, '/events/event-1');

    expect(find.text('No hemos podido cargar la quedada.'), findsOneWidget);
  });

  testWidgets('the polls of an event', (tester) async {
    polls.failure = PollFailure.network;
    await open(tester, '/events/event-1');

    expect(find.text('No hemos podido cargar las votaciones.'), findsOneWidget);
  });

  testWidgets('editing an event', (tester) async {
    events.failure = EventFailure.network;
    await open(tester, '/events/event-1/edit');

    expect(retryIn(EditEventScreen), findsOneWidget);
  });

  testWidgets('editing an event that does not exist', (tester) async {
    await open(tester, '/events/deleted/edit');

    expect(
      find.text('Solo quien organiza la quedada puede editarla.'),
      findsOneWidget,
    );
  });

  testWidgets('editing an event without knowing its polls', (tester) async {
    polls.failure = PollFailure.network;
    await open(tester, '/events/event-1/edit');

    expect(retryIn(EditEventScreen), findsOneWidget);
  });

  testWidgets('an invitation', (tester) async {
    events.failure = EventFailure.network;
    await open(tester, '/invite?code=abc');

    expect(find.textContaining('No hay conexión'), findsOneWidget);
  });

  testWidgets('the live map', (tester) async {
    locations.failure = LocationFailure.network;
    await open(tester, '/events/event-1/live');

    expect(retryIn(LiveMapScreen), findsOneWidget);
  });

  testWidgets('the profile', (tester) async {
    profiles.failure = ProfileFailure.network;
    await open(tester, '/profile');

    expect(retryIn(ProfileScreen), findsOneWidget);
  });

  testWidgets('what failed for the network comes back on its own', (
    tester,
  ) async {
    events.failure = EventFailure.network;
    await open(tester, '/events/event-1');
    expect(retryIn(EventDetailScreen), findsOneWidget);

    events.failure = null;
    await tester.pumpAndSettle();

    expect(retryIn(EventDetailScreen), findsNothing);
    expect(find.widgetWithText(AppBar, 'Cena'), findsOneWidget);
  });
}
