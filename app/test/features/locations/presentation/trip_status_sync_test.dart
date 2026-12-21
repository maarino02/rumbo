import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/app/app.dart';
import 'package:rumbo/core/clock_provider.dart';
import 'package:rumbo/features/events/domain/event_change.dart';
import 'package:rumbo/features/locations/data/device_location.dart';
import 'package:rumbo/features/locations/domain/device_location_failure.dart';
import 'package:rumbo/features/locations/domain/location_failure.dart';
import 'package:rumbo/features/locations/domain/travel_mode.dart';
import 'package:rumbo/features/locations/domain/trip_content.dart';
import 'package:rumbo/features/locations/presentation/sharing_notifier.dart';
import 'package:rumbo/features/places/domain/place.dart';

import '../../../helpers/fake_auth_repository.dart';
import '../../../helpers/fake_device_location.dart';
import '../../../helpers/fake_events_repository.dart';
import '../../../helpers/fake_locations_repository.dart';
import '../../../helpers/fake_trip_status.dart';

void main() {
  late FakeAuthRepository auth;
  late FakeEventsRepository events;
  late FakeLocationsRepository locations;
  late FakeDeviceLocation device;
  late FakeTripStatus status;
  late DateTime now;

  /// 2 km north of where the trip starts.
  final place = Place(
    latitude: FakeDeviceLocation.latitudeAt(2000),
    longitude: -3,
  );

  setUp(() {
    auth = FakeAuthRepository(user: testUser);
    events = FakeEventsRepository([
      testEvent(place: place),
      testEvent(id: 'event-2', title: 'Cine'),
    ]);
    locations = FakeLocationsRepository()
      ..estimate = (distanceM: 1200, eta: const Duration(minutes: 15));
    device = FakeDeviceLocation();
    status = FakeTripStatus();
    now = DateTime(2027, 1, 15, 20);
  });
  tearDown(() => auth.close());

  /// The whole app, on its first screen: what is shown outside must not depend
  /// on the screen of the event.
  Future<SharingNotifier> open(WidgetTester tester) async {
    await pumpAppAt(
      tester,
      auth,
      events: events,
      locations: locations,
      device: device,
      tripStatus: status,
      overrides: [
        clockProvider.overrideWithValue(() => now),
        canShareInBackgroundProvider.overrideWithValue(true),
      ],
    );
    return ProviderScope.containerOf(tester.element(find.byType(RumboApp)))
        .read(sharingProvider.notifier);
  }

  /// Shares the position at 0 metres.
  Future<SharingNotifier> share(WidgetTester tester) async {
    final sharing = await open(tester);
    await sharing.start('event-1', TravelMode.walking);
    await tester.pumpAndSettle();
    device.moveTo(0);
    await tester.pumpAndSettle();
    expect(status.calls, ['start', 'update']);
    return sharing;
  }

  testWidgets('starts with the permission, before any position', (
    tester,
  ) async {
    final sharing = await open(tester);
    device.pending = Completer();
    unawaited(sharing.start('event-1', TravelMode.walking));
    await tester.pumpAndSettle();
    expect(status.calls, isEmpty);

    device.pending!.complete();
    await tester.pumpAndSettle();
    expect(status.calls, ['start']);
    expect(status.content!.text, 'Buscando tu posición…');
  });

  testWidgets('shows nothing without the permission', (tester) async {
    final sharing = await open(tester);
    device.failure = DeviceLocationFailure.denied;
    await sharing.start('event-1', TravelMode.walking);
    await tester.pumpAndSettle();

    expect(status.calls, isEmpty);
  });

  testWidgets('says when the user arrives, and leads to the map', (
    tester,
  ) async {
    await share(tester);

    expect(
      status.content,
      TripContent(
        title: 'Cena',
        text: 'Llegas a las 20:15 · 1,2 km · A pie',
        shortText: '20:15',
        updatedAt: now,
        link: Uri.parse('rumbo://app/events/event-1/live'),
      ),
    );
  });

  testWidgets('changes with every position shared, and only then', (
    tester,
  ) async {
    await share(tester);
    now = now.add(const Duration(minutes: 5));
    locations.shareFailure = LocationFailure.network;
    await tester.pump(SharingNotifier.minInterval);
    device.moveTo(500);
    await tester.pumpAndSettle();
    expect(status.calls, ['start', 'update']);

    locations.shareFailure = null;
    await tester.pump(SharingNotifier.minInterval);
    await tester.pumpAndSettle();
    expect(status.calls, ['start', 'update', 'update']);
    expect(status.content!.text, startsWith('Llegas a las 20:20'));
    expect(status.content!.updatedAt, now);
  });

  testWidgets('follows the title of the event', (tester) async {
    await share(tester);
    events.events[0] = testEvent(title: 'Cena en casa', place: place);
    events.emit(const EventUpdated());
    await tester.pumpAndSettle();

    expect(status.calls, ['start', 'update', 'update']);
    expect(status.content!.title, 'Cena en casa');
  });

  testWidgets('ignores the changes of the event it does not show', (
    tester,
  ) async {
    await share(tester);
    events.events[0] = testEvent(
      place: place,
      startsAt: DateTime.utc(2099, 1, 16, 19),
    );
    events.emit(const EventUpdated());
    await tester.pumpAndSettle();

    expect(status.calls, ['start', 'update']);
  });

  group('ends', () {
    testWidgets('when the user stops', (tester) async {
      final sharing = await share(tester);
      await sharing.stop('event-1');
      await tester.pumpAndSettle();

      expect(status.calls, ['start', 'update', 'end']);
    });

    testWidgets('when the user says they have arrived', (tester) async {
      final sharing = await share(tester);
      await sharing.markArrived('event-1');
      await tester.pumpAndSettle();

      expect(status.calls, ['start', 'update', 'end']);
    });

    testWidgets('when the window of the event closes', (tester) async {
      await share(tester);
      locations.shareFailure = LocationFailure.cannotShare;
      await tester.pump(SharingNotifier.minInterval);
      device.moveTo(500);
      await tester.pumpAndSettle();

      expect(status.calls, ['start', 'update', 'end']);
    });

    testWidgets('when the session ends', (tester) async {
      await share(tester);
      auth.emit(null);
      await tester.pumpAndSettle();

      expect(status.calls, ['start', 'update', 'end']);
    });

    testWidgets('before another trip starts', (tester) async {
      final sharing = await share(tester);
      await sharing.start('event-2', TravelMode.walking);
      await tester.pumpAndSettle();
      expect(status.calls, ['start', 'update', 'end', 'start']);

      // The event was not loaded when the trip started.
      device.moveTo(0);
      await tester.pumpAndSettle();
      expect(status.content!.title, 'Cine');

      // The same event, but moving in another way.
      await sharing.start('event-2', TravelMode.cycling);
      await tester.pumpAndSettle();
      expect(status.calls.skip(5), ['end', 'start']);
    });
  });
}
