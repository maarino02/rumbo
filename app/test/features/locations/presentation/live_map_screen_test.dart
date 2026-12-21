import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/core/clock_provider.dart';
import 'package:rumbo/features/events/domain/event_change.dart';
import 'package:rumbo/features/events/domain/member_role.dart';
import 'package:rumbo/features/locations/domain/live_location.dart';
import 'package:rumbo/features/locations/domain/location_failure.dart';
import 'package:rumbo/features/locations/domain/locations_change.dart';
import 'package:rumbo/features/locations/presentation/live_map_screen.dart';
import 'package:rumbo/features/places/domain/place.dart';
import 'package:rumbo/features/profile/domain/profile.dart';

import '../../../helpers/fake_auth_repository.dart';
import '../../../helpers/fake_events_repository.dart';
import '../../../helpers/fake_locations_repository.dart';

const _place = Place(name: 'Plaza', latitude: 40.4348, longitude: -3.7038);

Profile _profile(String id, String name) =>
    Profile(id: id, displayName: name, updatedAt: DateTime.utc(2026));

void main() {
  late FakeAuthRepository auth;
  late FakeEventsRepository events;
  late FakeLocationsRepository locations;

  // The event goes from 20:00 to 22:00, so its window closes at 23:00.
  final start = DateTime(2027, 1, 15, 20);
  late DateTime now;

  LiveLocation luis({double latitude = 40.4168, int minutes = 10}) =>
      testLocation(
        latitude: latitude,
        updatedAt: now,
        eta: Duration(minutes: minutes),
      );

  setUp(() {
    now = start;
    auth = FakeAuthRepository(user: testUser);
    events = FakeEventsRepository([testEvent(startsAt: now, place: _place)]);
    events.members['event-1'] = [
      testMember(),
      testMember(
        id: 'member-2',
        profile: _profile('user-2', 'Luis'),
        role: MemberRole.attendee,
      ),
      testMember(
        id: 'member-3',
        profile: _profile('user-3', 'Marta'),
        role: MemberRole.attendee,
      ),
    ];
    locations = FakeLocationsRepository();
  });
  tearDown(() => auth.close());

  Future<void> open(WidgetTester tester, [String path = '/live']) => pumpAppAt(
    tester,
    auth,
    events: events,
    locations: locations,
    location: '/events/event-1$path',
    overrides: [clockProvider.overrideWithValue(() => now)],
  );

  /// The markers of the attendees, without the pin of the place.
  List<Marker> people(WidgetTester tester) => [
    for (final layer in tester.widgetList<MarkerLayer>(
      find.byType(MarkerLayer),
    ))
      ...layer.markers.where((marker) => marker.key != null),
  ];

  MapCamera camera(WidgetTester tester) =>
      MapCamera.of(tester.element(find.byType(MarkerLayer).first));

  testWidgets('opens from the event, and back goes to it', (tester) async {
    await open(tester, '');
    await tester.ensureVisible(find.text('Ver mapa'));
    await tester.tap(find.text('Ver mapa'));
    await tester.pumpAndSettle();
    expect(find.byType(LiveMapScreen), findsOneWidget);
    expect(currentLocation(tester).path, '/events/event-1/live');

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(currentLocation(tester).path, '/events/event-1');
  });

  testWidgets('shows each attendee on the map and when they arrive', (
    tester,
  ) async {
    locations.locations['event-1'] = [
      luis(minutes: 30),
      testLocation(
        id: 'location-2',
        userId: 'user-3',
        latitude: 40.42,
        updatedAt: now,
        eta: const Duration(minutes: 5),
      ),
    ];
    await open(tester);

    expect(people(tester).map((m) => m.point.latitude), {40.4168, 40.42});
    expect(find.bySemanticsLabel('Luis en el mapa'), findsOneWidget);
    expect(find.text('Llega a las 20:30 · 850 m'), findsOneWidget);
    expect(find.text('2 de camino'), findsOneWidget);
    // The first to arrive, first.
    expect(
      tester.getTopLeft(find.text('Marta')).dy,
      lessThan(tester.getTopLeft(find.text('Luis')).dy),
    );
    // The words that the terms of each service ask for.
    expect(
      find.text('© openrouteservice by HeiGIT | Data from OpenStreetMap'),
      findsOneWidget,
    );
    expect(find.text('© OpenStreetMap contributors'), findsOneWidget);
  });

  testWidgets('never draws a route', (tester) async {
    locations.locations['event-1'] = [luis()];
    await open(tester);

    expect(find.byType(PolylineLayer), findsNothing);
  });

  testWidgets('everybody is in the first view, and the map stays where the '
      'user leaves it', (tester) async {
    locations.locations['event-1'] = [luis()];
    await open(tester);
    const start = LatLng(40.4168, -3.7038);
    expect(camera(tester).visibleBounds.contains(start), isTrue);
    expect(
      camera(tester).visibleBounds.contains(const LatLng(40.4348, -3.7038)),
      isTrue,
    );
    final before = camera(tester).center;

    // Luis goes far away: their marker moves, the map does not.
    locations.emit(LocationShared(luis(latitude: 41)));
    await tester.pumpAndSettle();
    expect(people(tester).single.point.latitude, 41);
    expect(camera(tester).center, before);

    await tester.tap(find.byTooltip('Ver a todos'));
    await tester.pumpAndSettle();
    expect(
      camera(tester).visibleBounds.contains(const LatLng(41, -3.7038)),
      isTrue,
    );
  });

  testWidgets('tapping someone goes to them', (tester) async {
    locations.locations['event-1'] = [luis()];
    await open(tester);
    await tester.tap(find.text('Luis'));
    await tester.pumpAndSettle();

    expect(camera(tester).center.latitude, closeTo(40.4168, 0.0001));
    expect(camera(tester).zoom, 16);
  });

  testWidgets('an approximate location is an area', (tester) async {
    locations.locations['event-1'] = [
      testLocation(updatedAt: now, accuracyM: 2000),
      testLocation(id: 'location-2', userId: 'user-3', updatedAt: now),
    ];
    await open(tester);

    final circles = tester.widget<CircleLayer>(find.byType(CircleLayer));
    expect(circles.circles.single.radius, 2000);
    expect(circles.circles.single.useRadiusInMeter, isTrue);
  });

  testWidgets('without a place or anybody there is no map', (tester) async {
    events.events = [testEvent(startsAt: now)];
    await open(tester);

    expect(find.byType(FlutterMap), findsNothing);
    expect(find.text('Nadie está compartiendo su ubicación.'), findsOneWidget);

    locations.emit(LocationShared(luis()));
    await tester.pumpAndSettle();
    expect(find.byType(FlutterMap), findsOneWidget);
  });

  group('when the window closes', () {
    const closed = 'Ya no se comparte la ubicación en esta quedada.';

    testWidgets('nobody is shown, even if no deletion arrives', (tester) async {
      locations.locations['event-1'] = [luis()];
      now = DateTime(2027, 1, 15, 22, 59, 45);
      await open(tester);
      expect(people(tester), hasLength(1));
      expect(find.text(closed), findsNothing);

      now = DateTime(2027, 1, 15, 23);
      await tester.pump(const Duration(seconds: 30));
      await tester.pumpAndSettle();
      expect(find.text(closed), findsOneWidget);
      expect(find.byType(FlutterMap), findsNothing);
      expect(find.text('Luis'), findsNothing);
    });

    testWidgets('nor when the event is cancelled', (tester) async {
      locations.locations['event-1'] = [luis()];
      await open(tester);
      expect(people(tester), hasLength(1));

      events.events = [
        testEvent(startsAt: start, place: _place, cancelledAt: now),
      ];
      events.emit(const EventUpdated());
      await tester.pumpAndSettle();
      expect(find.text(closed), findsOneWidget);
      expect(find.text('Luis'), findsNothing);
    });

    testWidgets('a longer event shows them again', (tester) async {
      locations.locations['event-1'] = [luis()];
      now = DateTime(2027, 1, 15, 23);
      await open(tester);
      expect(find.text(closed), findsOneWidget);

      events.events = [
        testEvent(startsAt: start, place: _place, openEnded: true),
      ];
      events.emit(const EventUpdated());
      await tester.pumpAndSettle();
      expect(find.text(closed), findsNothing);
      expect(find.text('Luis'), findsOneWidget);
    });

    testWidgets('before it opens there is nobody, but it is not over', (
      tester,
    ) async {
      // The event was moved to later, and the deletion has not arrived.
      locations.locations['event-1'] = [luis()];
      now = DateTime(2027, 1, 15, 18, 59);
      await open(tester);

      expect(find.text(closed), findsNothing);
      expect(find.text('Luis'), findsNothing);
      expect(
        find.text('Nadie está compartiendo su ubicación.'),
        findsOneWidget,
      );
    });

    testWidgets('nor without a date', (tester) async {
      events.events = [testEvent(undated: true, place: _place)];
      locations.locations['event-1'] = [luis()];
      await open(tester);

      expect(find.text(closed), findsNothing);
      expect(people(tester), isEmpty);
    });
  });

  group('a position that is out of date', () {
    double opacity(WidgetTester tester) => tester
        .widget<Opacity>(
          find.descendant(
            of: find.bySemanticsLabel('Luis en el mapa'),
            matching: find.byType(Opacity),
          ),
        )
        .opacity;

    testWidgets('fades as time passes, until a new one comes', (tester) async {
      locations.locations['event-1'] = [luis()];
      now = start.add(const Duration(minutes: 2));
      await open(tester);
      expect(opacity(tester), 1);

      now = start.add(const Duration(minutes: 2, seconds: 30));
      await tester.pump(const Duration(seconds: 30));
      await tester.pumpAndSettle();
      expect(opacity(tester), 0.5);
      expect(find.textContaining('hace 2 min'), findsOneWidget);

      locations.emit(LocationShared(testLocation(updatedAt: now)));
      await tester.pumpAndSettle();
      expect(opacity(tester), 1);
    });

    testWidgets('does not fade for someone who has arrived', (tester) async {
      locations.locations['event-1'] = [
        testLocation(updatedAt: start, arrivedAt: start),
      ];
      now = start.add(const Duration(hours: 1));
      await open(tester);

      expect(opacity(tester), 1);
    });
  });

  testWidgets('can load again after an error', (tester) async {
    locations.failure = LocationFailure.network;
    await open(tester);
    expect(find.text('No hemos podido cargar el mapa.'), findsOneWidget);

    locations.failure = null;
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(find.byType(FlutterMap), findsOneWidget);
  });

  testWidgets('shows nobody once the event is deleted', (tester) async {
    locations.locations['event-1'] = [luis()];
    await open(tester);
    events.emit(const EventDeleted());
    await tester.pumpAndSettle();

    expect(find.text('Luis'), findsNothing);
  });
}
