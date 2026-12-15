import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/app/app.dart';
import 'package:rumbo/features/locations/domain/device_location_failure.dart';
import 'package:rumbo/features/locations/domain/location_failure.dart';
import 'package:rumbo/features/locations/domain/sharing_state.dart';
import 'package:rumbo/features/locations/domain/travel_mode.dart';
import 'package:rumbo/features/locations/presentation/location_texts.dart';
import 'package:rumbo/features/locations/presentation/sharing_notifier.dart';

import '../helpers/fake_auth_repository.dart';
import '../helpers/fake_device_location.dart';
import '../helpers/fake_events_repository.dart';
import '../helpers/fake_locations_repository.dart';

const _strip = 'Compartiendo tu ubicación en Cena';

void main() {
  late FakeAuthRepository auth;
  late FakeEventsRepository events;
  late FakeLocationsRepository locations;
  late FakeDeviceLocation device;

  setUp(() {
    auth = FakeAuthRepository(user: testUser);
    events = FakeEventsRepository([testEvent()]);
    events.members['event-1'] = [testMember()];
    locations = FakeLocationsRepository();
    device = FakeDeviceLocation();
  });
  tearDown(() => auth.close());

  Future<void> open(WidgetTester tester, String location) => pumpAppAt(
    tester,
    auth,
    events: events,
    locations: locations,
    device: device,
    location: location,
  );

  Future<void> share(WidgetTester tester) async {
    final container = ProviderScope.containerOf(
      tester.element(find.byType(RumboApp)),
    );
    await container
        .read(sharingProvider.notifier)
        .start('event-1', TravelMode.walking);
    await tester.pumpAndSettle();
  }

  testWidgets('is on every screen only while sharing', (tester) async {
    await open(tester, '/');
    expect(find.textContaining('Compartiendo tu ubicación'), findsNothing);

    await share(tester);
    expect(find.text(_strip), findsOneWidget);
    await goTo(tester, '/profile');
    expect(find.text(_strip), findsOneWidget);

    await tester.tap(find.text('Parar'));
    await tester.pumpAndSettle();
    expect(find.text(_strip), findsNothing);
    expect(locations.sent, ['stop event-1']);
  });

  testWidgets('screen readers can find it and stop', (tester) async {
    await open(tester, '/');
    await share(tester);

    expect(find.semantics.byLabel(_strip), findsOne);
    expect(find.semantics.byLabel('Parar'), findsOne);
  });

  testWidgets('goes to the event', (tester) async {
    await open(tester, '/');
    await share(tester);
    await tester.tap(find.text(_strip));
    await tester.pumpAndSettle();

    expect(currentLocation(tester).path, '/events/event-1');
  });

  testWidgets('the screen below keeps its state', (tester) async {
    await open(tester, '/events/new');
    await tester.enterText(find.byType(TextFormField).first, 'A medias');
    await share(tester);
    expect(find.text('A medias'), findsOneWidget);

    await tester.tap(find.text('Parar'));
    await tester.pumpAndSettle();
    expect(find.text('A medias'), findsOneWidget);
  });

  testWidgets('says why sharing stopped on its own', (tester) async {
    await open(tester, '/');
    await share(tester);
    device.moveTo(0);
    await tester.pumpAndSettle();
    device.fail(DeviceLocationFailure.disabled);
    await tester.pumpAndSettle();

    expect(
      find.text(sharingStopMessage(SharingStopReason.locationDisabled)),
      findsOneWidget,
    );
    expect(find.text(_strip), findsNothing);
  });

  testWidgets('says that the position could not be deleted', (tester) async {
    locations.stopFailure = LocationFailure.network;
    await open(tester, '/');
    await share(tester);
    await tester.tap(find.text('Parar'));
    await tester.pumpAndSettle();

    expect(
      find.text(locationFailureMessage(LocationFailure.network)),
      findsOneWidget,
    );
  });

  testWidgets('leaves the status bar to the strip', (tester) async {
    tester.view.padding = const FakeViewPadding(top: 90);
    addTearDown(tester.view.reset);
    await open(tester, '/');
    final before = tester.getSize(find.byType(AppBar)).height;
    await share(tester);

    final padding = 90 / tester.view.devicePixelRatio;
    expect(tester.getSize(find.byType(AppBar)).height, before - padding);
    expect(tester.getTopLeft(find.text(_strip)).dy, greaterThan(padding));
  });
}
