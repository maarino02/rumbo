import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/core/clock_provider.dart';
import 'package:rumbo/features/events/domain/members_change.dart';
import 'package:rumbo/features/events/domain/rsvp.dart';
import 'package:rumbo/features/locations/data/device_location.dart';
import 'package:rumbo/features/locations/domain/device_location_failure.dart';
import 'package:rumbo/features/locations/domain/location_failure.dart';
import 'package:rumbo/features/locations/domain/locations_change.dart';
import 'package:rumbo/features/locations/domain/sharing_state.dart';
import 'package:rumbo/features/locations/domain/travel_mode.dart';
import 'package:rumbo/features/locations/presentation/location_texts.dart';
import 'package:rumbo/features/places/domain/place.dart';
import 'package:rumbo/features/profile/domain/profile.dart';

import '../../../helpers/fake_auth_repository.dart';
import '../../../helpers/fake_device_location.dart';
import '../../../helpers/fake_events_repository.dart';
import '../../../helpers/fake_locations_repository.dart';

const _share = 'Compartir mi ubicación';
const _stop = 'Dejar de compartir';
const _arrived = 'He llegado';

/// About 300 m from the position of [testLocation].
const _near = Place(latitude: 40.4195, longitude: -3.7038);

void main() {
  late FakeAuthRepository auth;
  late FakeEventsRepository events;
  late FakeLocationsRepository locations;
  late FakeDeviceLocation device;
  late DateTime now;
  late bool inBackground;

  // From 20:00 to 22:00, so the window goes from 19:00 to 23:00. Local time,
  // like the one on the screen.
  final start = DateTime(2027, 1, 15, 20);

  setUp(() {
    auth = FakeAuthRepository(user: testUser);
    events = FakeEventsRepository([testEvent(startsAt: start)]);
    events.members['event-1'] = [testMember()];
    locations = FakeLocationsRepository();
    device = FakeDeviceLocation();
    now = start;
    inBackground = true;
  });
  tearDown(() => auth.close());

  Future<void> openEvent(WidgetTester tester) => pumpAppAt(
    tester,
    auth,
    events: events,
    locations: locations,
    device: device,
    location: '/events/event-1',
    overrides: [
      clockProvider.overrideWithValue(() => now),
      canShareInBackgroundProvider.overrideWithValue(inBackground),
    ],
  );

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text));
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  /// Starts to share, walking.
  Future<void> startSharing(WidgetTester tester) async {
    await tap(tester, _share);
    await tap(tester, 'Empezar a compartir');
  }

  group('the sheet says what happens on leaving the app', () {
    for (final background in [true, false]) {
      testWidgets(background ? 'on Android and iOS' : 'on the web', (
        tester,
      ) async {
        inBackground = background;
        await openEvent(tester);
        await tap(tester, _share);

        expect(
          find.textContaining(whileSharingText(inBackground: background)),
          findsOneWidget,
        );
      });
    }
  });

  group('depending on the window', () {
    testWidgets('before it opens, says when', (tester) async {
      now = DateTime(2027, 1, 15, 12);
      await openEvent(tester);

      expect(
        find.text('Podrás compartir tu ubicación desde las 19:00'),
        findsOneWidget,
      );
      expect(find.text(_share), findsNothing);
      expect(locations.fetches, 0, reason: 'nobody can be sharing');
    });

    testWidgets('on another day, with the day', (tester) async {
      now = DateTime(2027, 1, 14, 12);
      await openEvent(tester);

      expect(
        find.text('Podrás compartir tu ubicación desde el vie, 15 ene, 19:00'),
        findsOneWidget,
      );
    });

    testWidgets('opens and closes with the screen on', (tester) async {
      now = DateTime(2027, 1, 15, 18, 59);
      await openEvent(tester);
      expect(find.text(_share), findsNothing);

      now = DateTime(2027, 1, 15, 19);
      await tester.pump(const Duration(seconds: 30));
      await tester.pumpAndSettle();
      expect(find.text(_share), findsOneWidget);

      now = DateTime(2027, 1, 15, 23);
      await tester.pump(const Duration(seconds: 30));
      await tester.pumpAndSettle();
      expect(find.text('En camino'), findsNothing);
      expect(find.textContaining('Podrás compartir'), findsNothing);
    });

    testWidgets('nothing without a date', (tester) async {
      events.events = [testEvent(undated: true)];
      await openEvent(tester);

      expect(find.textContaining('compartir tu ubicación'), findsNothing);
      expect(find.text(_share), findsNothing);
    });
  });

  group('sharing', () {
    testWidgets('asks how, says until when, and then starts', (tester) async {
      await openEvent(tester);
      await tap(tester, _share);
      expect(find.textContaining('hasta las 23:00'), findsOneWidget);
      expect(device.isOn, isFalse);

      await tap(tester, 'En bici');
      await tap(tester, 'Empezar a compartir');
      expect(find.text('Buscando tu posición…'), findsOneWidget);

      device.moveTo(0);
      await tester.pumpAndSettle();
      expect(locations.travelModes, [TravelMode.cycling]);
      expect(find.text('Estás compartiendo tu ubicación.'), findsOneWidget);
    });

    testWidgets('closing the panel shares nothing', (tester) async {
      await openEvent(tester);
      await tap(tester, _share);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      expect(locations.sent, isEmpty);
      expect(device.isOn, isFalse);
      expect(find.text(_share), findsOneWidget);
    });

    testWidgets('can stop', (tester) async {
      await openEvent(tester);
      await startSharing(tester);
      await tap(tester, _stop);

      expect(locations.sent, ['stop event-1']);
      expect(device.isOn, isFalse);
      expect(find.text(_share), findsOneWidget);
    });

    testWidgets('can stop while the permission is being asked', (tester) async {
      device.pending = Completer();
      await openEvent(tester);
      await startSharing(tester);
      await tap(tester, _stop);

      expect(find.text(_share), findsOneWidget);
      device.pending!.complete();
      await tester.pumpAndSettle();
      expect(device.isOn, isFalse);
    });

    testWidgets('says that the position could not be deleted', (tester) async {
      locations.stopFailure = LocationFailure.network;
      await openEvent(tester);
      await startSharing(tester);
      await tap(tester, _stop);

      expect(
        find.text(locationFailureMessage(LocationFailure.network)),
        findsOneWidget,
      );
    });

    testWidgets('not after answering that they are not going', (tester) async {
      events.members['event-1'] = [testMember(rsvp: Rsvp.notGoing)];
      await openEvent(tester);

      expect(find.textContaining('Has respondido que no vas'), findsOneWidget);
      expect(find.text(_share), findsNothing);
    });
  });

  group('when it cannot read the position', () {
    testWidgets('says why and offers the settings that fix it', (tester) async {
      device.failure = DeviceLocationFailure.deniedForever;
      await openEvent(tester);
      await startSharing(tester);

      expect(
        find.text(
          sharingStopMessage(SharingStopReason.permissionDeniedForever),
        ),
        findsOneWidget,
      );
      await tap(tester, 'Abrir ajustes');
      expect(device.settingsOpened, [
        SharingStopReason.permissionDeniedForever,
      ]);
    });

    testWidgets('only offers to try again when the app can ask', (
      tester,
    ) async {
      device.failure = DeviceLocationFailure.denied;
      await openEvent(tester);
      await startSharing(tester);

      expect(
        find.text(sharingStopMessage(SharingStopReason.permissionDenied)),
        findsOneWidget,
      );
      expect(find.text('Abrir ajustes'), findsNothing);
      expect(find.text(_share), findsOneWidget);
    });

    testWidgets('offers no settings in a browser', (tester) async {
      device
        ..failure = DeviceLocationFailure.deniedForever
        ..canOpenSettings = false;
      await openEvent(tester);
      await startSharing(tester);

      expect(find.text('Abrir ajustes'), findsNothing);
    });
  });

  group('"I have arrived"', () {
    setUp(() {
      events.events = [testEvent(startsAt: start, place: _near)];
      locations.locations['event-1'] = [
        testLocation(userId: testUser.id, updatedAt: start),
      ];
    });

    testWidgets('marks it near the place', (tester) async {
      await openEvent(tester);
      locations.locations['event-1'] = [
        testLocation(userId: testUser.id, updatedAt: start, arrivedAt: start),
      ];
      await tap(tester, _arrived);

      expect(locations.sent, ['arrive event-1']);
      // Loaded again, without waiting for Realtime.
      expect(find.textContaining('Has llegado.'), findsOneWidget);
      expect(find.text(_arrived), findsNothing);
      expect(find.text('1 ha llegado'), findsOneWidget);
    });

    testWidgets('is not offered far from it', (tester) async {
      events.events = [
        testEvent(
          startsAt: start,
          place: const Place(latitude: 40.43, longitude: -3.7038),
        ),
      ];
      await openEvent(tester);

      expect(find.text('1 de camino'), findsOneWidget);
      expect(find.text(_arrived), findsNothing);
    });

    testWidgets('says why the server rejected it', (tester) async {
      locations.arriveFailure = LocationFailure.tooFar;
      await openEvent(tester);
      await tap(tester, _arrived);

      expect(
        find.text(locationFailureMessage(LocationFailure.tooFar)),
        findsOneWidget,
      );
      // And they can try again.
      locations.arriveFailure = null;
      await tap(tester, _arrived);
      expect(locations.sent, ['arrive event-1', 'arrive event-1']);
      expect(
        find.text(locationFailureMessage(LocationFailure.tooFar)),
        findsNothing,
      );
    });
  });

  testWidgets('a position from before the app was closed can be deleted or '
      'shared again', (tester) async {
    locations.locations['event-1'] = [
      testLocation(userId: testUser.id, updatedAt: start),
    ];
    await openEvent(tester);
    expect(
      find.textContaining('Ya no estás enviando tu ubicación'),
      findsOneWidget,
    );
    expect(find.text('Volver a compartir'), findsOneWidget);

    locations.locations['event-1'] = [];
    await tap(tester, 'Borrar mi ubicación');
    expect(locations.sent, ['stop event-1']);
    expect(find.text(_share), findsOneWidget);
  });

  testWidgets('counts who is coming, in real time', (tester) async {
    final luis = Profile(
      id: 'user-2',
      displayName: 'Luis',
      updatedAt: DateTime.utc(2026),
    );
    await openEvent(tester);
    expect(find.text('Nadie está compartiendo su ubicación.'), findsOneWidget);

    events.members['event-1'] = [
      testMember(),
      testMember(id: 'member-2', profile: luis),
    ];
    events.emitMembers(const MembersChanged());
    locations.emit(LocationShared(testLocation()));
    await tester.pumpAndSettle();
    expect(find.text('1 de camino'), findsOneWidget);
    // Luis is sharing, not the user.
    expect(find.text(_share), findsOneWidget);
  });

  testWidgets('can load again after an error', (tester) async {
    locations.failure = LocationFailure.network;
    await openEvent(tester);
    expect(find.textContaining('No hemos podido cargar quién'), findsOneWidget);

    locations.failure = null;
    await tap(tester, 'Reintentar');
    expect(find.text('Nadie está compartiendo su ubicación.'), findsOneWidget);
  });
}
