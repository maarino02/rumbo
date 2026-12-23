import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/core/presentation/link_launcher.dart';
import 'package:rumbo/features/events/domain/event.dart';
import 'package:rumbo/features/events/domain/event_change.dart';
import 'package:rumbo/features/events/domain/event_failure.dart';
import 'package:rumbo/features/events/domain/member_role.dart';
import 'package:rumbo/features/events/domain/members_change.dart';
import 'package:rumbo/features/events/domain/rsvp.dart';
import 'package:rumbo/features/events/presentation/event_detail_screen.dart';
import 'package:rumbo/features/events/presentation/event_failure_message.dart';
import 'package:rumbo/features/events/presentation/event_providers.dart';
import 'package:rumbo/features/places/domain/place.dart';
import 'package:rumbo/features/profile/domain/profile.dart';

import '../../../helpers/fake_auth_repository.dart';
import '../../../helpers/fake_events_repository.dart';
import '../../../helpers/fake_tile_provider.dart';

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

  Future<void> openEvent(
    WidgetTester tester, [
    String id = 'event-1',
    bool settle = true,
  ]) => pumpAppAt(
    tester,
    auth,
    events: events,
    location: '/events/$id',
    settle: settle,
  );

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
    expect(find.textContaining('jue, 15 ene 2099 ·'), findsOneWidget);
    expect(find.text('Casa de Ana'), findsOneWidget);
    expect(find.text('Trae postre'), findsOneWidget);
    expect(find.text('Organiza Ana'), findsOneWidget);
    expect(find.text('1 va · 1 sin responder'), findsOneWidget);
    expect(find.text('Organizador · Va'), findsOneWidget);
    expect(find.text('Sin responder'), findsOneWidget);
  });

  testWidgets('a place with only a name has no map', (tester) async {
    await openEvent(tester);

    expect(find.text('Casa de Ana'), findsOneWidget);
    expect(find.byType(FlutterMap), findsNothing);
  });

  testWidgets('a place with coordinates is shown on a map', (tester) async {
    events = FakeEventsRepository([
      const Event(
        id: 'event-1',
        organizerId: 'user-1',
        title: 'Cena',
        inviteCode: 'code',
        place: Place(
          name: 'Plaza Mayor',
          latitude: 40.4155,
          longitude: -3.7074,
        ),
      ),
    ]);
    events.members['event-1'] = [testMember()];
    FakeTileProvider.made.clear();

    await openEvent(tester);

    expect(find.text('Plaza Mayor'), findsOneWidget);
    expect(find.byType(FlutterMap), findsOneWidget);
    expect(find.bySemanticsLabel('Lugar en el mapa'), findsOneWidget);
    // Required by OpenStreetMap wherever their tiles are shown.
    expect(find.text('© OpenStreetMap contributors'), findsOneWidget);

    // The tiles come from OpenStreetMap, and the requests say who sends them.
    final tiles = FakeTileProvider.made.single;
    expect(tiles.requestedUrls, isNotEmpty);
    expect(
      tiles.requestedUrls,
      everyElement(startsWith('https://tile.openstreetmap.org/16/')),
    );
    expect(
      tiles.headers['User-Agent'],
      'flutter_map (io.github.maarino02.rumbo)',
    );
  });

  group('links', () {
    final opened = <Uri>[];
    const plaza = Place(
      name: 'Plaza Mayor',
      latitude: 40.4155,
      longitude: -3.7074,
    );

    setUp(opened.clear);

    Future<void> openWith(WidgetTester tester, Event event) {
      events = FakeEventsRepository([event]);
      events.members['event-1'] = [testMember()];
      return pumpAppAt(
        tester,
        auth,
        events: events,
        location: '/events/event-1',
        overrides: [
          linkLauncherProvider.overrideWithValue((url) async {
            opened.add(url);
            return true;
          }),
        ],
      );
    }

    testWidgets('"Cómo llegar" opens the route in Google Maps', (tester) async {
      await openWith(tester, testEvent(place: plaza));
      await tester.tap(find.text('Cómo llegar'));

      expect(opened.single.host, 'www.google.com');
      expect(opened.single.queryParameters['destination'], '40.4155,-3.7074');
    });

    testWidgets('on an iPhone, in Apple Maps', (tester) async {
      // A debug variable: it must be put back before the test ends.
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        await openWith(tester, testEvent(place: plaza));
        await tester.tap(find.text('Cómo llegar'));
        expect(opened.single.host, 'maps.apple.com');
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('a point without a name still has a route', (tester) async {
      await openWith(
        tester,
        testEvent(place: const Place(latitude: 40.4155, longitude: -3.7074)),
      );
      expect(find.text('Ubicación en el mapa'), findsOneWidget);
      expect(find.text('Cómo llegar'), findsOneWidget);
    });

    testWidgets('a place with only a name has no route', (tester) async {
      await openWith(tester, testEvent(place: const Place(name: 'Casa')));
      expect(find.text('Casa'), findsOneWidget);
      expect(find.text('Cómo llegar'), findsNothing);
    });

    testWidgets('"Al calendario" opens Google Calendar with the event', (
      tester,
    ) async {
      await openWith(tester, testEvent());
      await tester.tap(find.text('Al calendario'));

      expect(opened.single.host, 'calendar.google.com');
      expect(opened.single.queryParameters['text'], 'Cena');
      expect(
        opened.single.queryParameters['details'],
        '$testWebUrl/events/event-1',
      );
    });

    testWidgets('without a date there is nothing to add', (tester) async {
      await openWith(tester, testEvent(undated: true));
      expect(find.text('Al calendario'), findsNothing);
    });

    testWidgets('a cancelled event has neither', (tester) async {
      await openWith(
        tester,
        testEvent(place: plaza, cancelledAt: DateTime.utc(2027, 1, 1)),
      );
      expect(find.text('Plaza Mayor'), findsOneWidget);
      expect(find.text('Al calendario'), findsNothing);
      expect(find.text('Cómo llegar'), findsNothing);
    });
  });

  testWidgets('changing the answer updates the members', (tester) async {
    await openEvent(tester);

    await tester.ensureVisible(_answer('Quizá'));
    await tester.pumpAndSettle();
    await tester.tap(_answer('Quizá'));
    await tester.pumpAndSettle();

    expect(find.text('1 quizá · 1 sin responder'), findsOneWidget);
    expect(find.text('Organizador · Quizá'), findsOneWidget);
  });

  testWidgets('a failed answer is reported and not applied', (tester) async {
    await openEvent(tester);
    events.failure = EventFailure.network;

    await tester.ensureVisible(_answer('No voy'));
    await tester.pumpAndSettle();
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

  group('in real time', () {
    const notFound = 'Esta quedada no existe o ya no tienes acceso.';

    /// What the organizer would see after editing the title.
    void rename(String title) => events.events = [
      Event(
        id: _cena.id,
        organizerId: _cena.organizerId,
        title: title,
        inviteCode: _cena.inviteCode,
        description: _cena.description,
        startsAt: _cena.startsAt,
        endsAt: _cena.endsAt,
        place: _cena.place,
      ),
    ];

    testWidgets('subscribes before loading', (tester) async {
      await openEvent(tester);

      expect(events.eventCalls, ['watch', 'fetch']);
      expect(events.subscriptions, 1);
    });

    testWidgets('waits for the subscription to load', (tester) async {
      events.autoSubscribe = false;
      // Not settled: the spinner never stops, and settling would let
      // the time pass.
      await openEvent(tester, 'event-1', false);

      expect(events.eventFetches, 0);
      expect(find.text('Organiza Ana'), findsNothing);

      events.emit(const EventSubscribed());
      await tester.pumpAndSettle();

      expect(events.eventFetches, 1);
      expect(find.text('Organiza Ana'), findsOneWidget);
    });

    testWidgets('without a subscription, loads anyway after a while', (
      tester,
    ) async {
      events.autoSubscribe = false;
      // Not settled: the spinner never stops, and settling would let
      // the time pass.
      await openEvent(tester, 'event-1', false);
      await tester.pump(
        EventNotifier.subscribeTimeout - const Duration(seconds: 1),
      );
      expect(events.eventFetches, 0);

      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();

      expect(events.eventFetches, 1);
      expect(find.text('Organiza Ana'), findsOneWidget);

      // A late confirmation may come after changes that were missed.
      events.emit(const EventSubscribed());
      await tester.pumpAndSettle();

      expect(events.eventFetches, 2);
    });

    testWidgets('a changed event is loaded again, still showing the old one', (
      tester,
    ) async {
      await openEvent(tester);
      rename('Cena de Navidad');
      events.fetchEventPending = Completer();

      events.emit(const EventUpdated());
      await tester.pump();

      expect(events.eventFetches, 2);
      // No loading state: the event stays on screen meanwhile.
      expect(find.text('Organiza Ana'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);

      events.fetchEventPending!.complete();
      await tester.pumpAndSettle();

      expect(find.text('Cena de Navidad'), findsOneWidget);
    });

    testWidgets('changes during a load cost one more request', (tester) async {
      events.fetchEventPending = Completer();
      // Not settled: the spinner never stops, and settling would let
      // the time pass.
      await openEvent(tester, 'event-1', false);

      // The load started before the change: what it reads may be old.
      rename('Cena de Navidad');
      events
        ..emit(const EventUpdated())
        ..emit(const EventUpdated());
      await tester.pump();
      events.fetchEventPending!.complete();
      await tester.pumpAndSettle();

      expect(events.eventFetches, 2);
      expect(find.text('Cena de Navidad'), findsOneWidget);
    });

    testWidgets('a deleted event says so without asking', (tester) async {
      await openEvent(tester);

      events.emit(const EventDeleted());
      await tester.pumpAndSettle();

      expect(find.text(notFound), findsOneWidget);
      // Nor in the bar: its menu would act on an event that is gone.
      expect(find.text('Cena'), findsNothing);
      expect(find.byIcon(Icons.more_vert), findsNothing);
      expect(events.eventFetches, 1);
    });

    testWidgets('a reload that no longer finds it says so', (tester) async {
      await openEvent(tester);
      // Deleted, or the user was removed from it.
      events.events = [];

      events.emit(const EventUpdated());
      await tester.pumpAndSettle();

      expect(find.text(notFound), findsOneWidget);
    });

    testWidgets('a failed reload keeps the event on screen', (tester) async {
      await openEvent(tester);
      events.failure = EventFailure.network;

      events.emit(const EventUpdated());
      await tester.pumpAndSettle();

      expect(find.text('Organiza Ana'), findsOneWidget);
      expect(find.text('No hemos podido cargar la quedada.'), findsNothing);
    });

    testWidgets('after a reconnection the event is loaded again', (
      tester,
    ) async {
      await openEvent(tester);

      events.emit(const EventSubscribed());
      await tester.pumpAndSettle();

      expect(events.eventFetches, 2);
    });

    testWidgets('pulling to refresh keeps the subscription', (tester) async {
      await openEvent(tester);

      await tester.fling(find.text('Organiza Ana'), const Offset(0, 400), 1000);
      await tester.pumpAndSettle();

      expect(events.eventCalls, ['watch', 'fetch', 'fetch']);
    });

    testWidgets('leaving the event closes the subscription', (tester) async {
      await openEvent(tester);

      await goTo(tester, '/');

      expect(events.eventCalls.last, 'cancel');
      expect(events.subscriptions, 0);
      expect(events.memberSubscriptions, 0);
    });

    testWidgets('someone who joins appears with their name', (tester) async {
      await openEvent(tester);
      events.members['event-1']!.add(
        testMember(
          id: 'member-3',
          profile: Profile(
            id: 'user-3',
            displayName: 'Marta',
            updatedAt: DateTime.utc(2026, 12, 2),
          ),
          role: MemberRole.attendee,
          rsvp: null,
        ),
      );

      events.emitMembers(const MembersChanged());
      await tester.pumpAndSettle();

      expect(find.text('Marta'), findsOneWidget);
      expect(find.text('1 va · 2 sin responder'), findsOneWidget);
    });

    testWidgets('an answer is shown without asking again', (tester) async {
      await openEvent(tester);

      events.emitMembers(const RsvpChanged('member-2', Rsvp.maybe));
      await tester.pumpAndSettle();

      expect(find.text('1 va · 1 quizá'), findsOneWidget);
      expect(events.memberFetches, 1);
    });

    testWidgets('an answer of someone not in the list loads it again', (
      tester,
    ) async {
      await openEvent(tester);

      events.emitMembers(const RsvpChanged('member-3', Rsvp.going));
      await tester.pumpAndSettle();

      expect(events.memberFetches, 2);
    });

    testWidgets('someone who leaves disappears without asking again', (
      tester,
    ) async {
      await openEvent(tester);

      events.emitMembers(const MemberRemoved('member-2'));
      await tester.pumpAndSettle();

      expect(find.text('Luis'), findsNothing);
      expect(find.text('1 va'), findsOneWidget);
      expect(events.memberFetches, 1);
      expect(events.eventFetches, 1);
    });

    testWidgets('someone leaving another event changes nothing', (
      tester,
    ) async {
      await openEvent(tester);

      // Deletes cannot be filtered: they arrive for every event.
      events.emitMembers(const MemberRemoved('member-of-another-event'));
      await tester.pumpAndSettle();

      expect(find.text('1 va · 1 sin responder'), findsOneWidget);
      expect(events.memberFetches, 1);
      expect(events.eventFetches, 1);
    });

    testWidgets('when the user is removed, the event leaves the screen', (
      tester,
    ) async {
      await openEvent(tester);
      // Row-Level Security no longer lets the user read it.
      events.events = [];

      events.emitMembers(const MemberRemoved('member-1'));
      await tester.pumpAndSettle();

      expect(find.text(notFound), findsOneWidget);
      expect(find.text('Cena'), findsNothing);
    });

    testWidgets('pulling to refresh loads the members again', (tester) async {
      await openEvent(tester);

      await tester.fling(find.text('Organiza Ana'), const Offset(0, 400), 1000);
      await tester.pumpAndSettle();

      expect(events.memberFetches, 2);
      expect(events.memberSubscriptions, 1);
    });
  });
}
