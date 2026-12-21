import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/core/clock_provider.dart';
import 'package:rumbo/features/auth/data/auth_repository.dart';
import 'package:rumbo/features/locations/data/device_location.dart';
import 'package:rumbo/features/locations/data/locations_repository.dart';
import 'package:rumbo/features/locations/domain/device_location_failure.dart';
import 'package:rumbo/features/locations/domain/device_position.dart';
import 'package:rumbo/features/locations/domain/location_failure.dart';
import 'package:rumbo/features/locations/domain/locations_change.dart';
import 'package:rumbo/features/locations/domain/shared_position.dart';
import 'package:rumbo/features/locations/domain/sharing_state.dart';
import 'package:rumbo/features/locations/domain/travel_mode.dart';
import 'package:rumbo/features/locations/presentation/location_providers.dart';
import 'package:rumbo/features/locations/presentation/sharing_notifier.dart';

import '../../../helpers/fake_auth_repository.dart';
import '../../../helpers/fake_device_location.dart';
import '../../../helpers/fake_locations_repository.dart';

void main() {
  late FakeAuthRepository auth;
  late FakeDeviceLocation device;
  late FakeLocationsRepository repository;
  late ProviderContainer container;

  /// Whether sharing can go on in the background: false is the web.
  late bool inBackground;

  final now = DateTime(2027, 1, 15, 20);

  setUp(() {
    inBackground = false;
    auth = FakeAuthRepository(user: testUser);
    device = FakeDeviceLocation();
    repository = FakeLocationsRepository();
    container = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        authRepositoryProvider.overrideWithValue(auth),
        deviceLocationProvider.overrideWithValue(device),
        locationsRepositoryProvider.overrideWithValue(repository),
        clockProvider.overrideWithValue(() => now),
        canShareInBackgroundProvider.overrideWith((ref) => inBackground),
      ],
    );
  });

  SharingNotifier notifier() => container.read(sharingProvider.notifier);
  SharingState state() => container.read(sharingProvider);

  /// Sharing on foot, whatever the last position is.
  Matcher on(SharingPhase phase, {String eventId = 'event-1'}) =>
      isA<SharingOn>()
          .having((s) => s.eventId, 'eventId', eventId)
          .having((s) => s.travelMode, 'travelMode', TravelMode.walking)
          .having((s) => s.phase, 'phase', phase);

  String share(double metres) =>
      'share ${FakeDeviceLocation.latitudeAt(metres)}';

  /// `testWidgets` although there are no widgets: its clock only moves with
  /// `pump(duration)`, and it can send the app to the background.
  void testSharing(
    String description,
    Future<void> Function(WidgetTester tester) body,
  ) => testWidgets(description, (tester) async {
    // A timer left running at the end of the test is an error.
    addTearDown(
      () => tester.binding.handleAppLifecycleStateChanged(
        AppLifecycleState.resumed,
      ),
    );
    try {
      await body(tester);
    } finally {
      container.dispose();
    }
    await tester.pump();
  });

  Future<void> moveTo(WidgetTester tester, double metres) async {
    device.moveTo(metres);
    await tester.pump();
  }

  /// Shares the position at 0 metres.
  Future<void> startSharing(WidgetTester tester) async {
    await notifier().start('event-1', TravelMode.walking);
    await tester.pump();
    await moveTo(tester, 0);
    expect(state(), on(SharingPhase.sharing));
  }

  Future<void> hide(WidgetTester tester) async {
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pump();
  }

  Future<void> show(WidgetTester tester) async {
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pump();
  }

  group('what it sends', () {
    testSharing('the first position as soon as it is known', (tester) async {
      await notifier().start('event-1', TravelMode.walking);
      expect(state(), on(SharingPhase.locating));
      expect(repository.sent, isEmpty);

      await moveTo(tester, 0);

      expect(repository.sent, [share(0)]);
      expect(repository.travelModes, [TravelMode.walking]);
      expect(state(), on(SharingPhase.sharing));
    });

    testSharing('only the last position when the 20 s are over', (
      tester,
    ) async {
      await startSharing(tester);
      await moveTo(tester, 50);
      await moveTo(tester, 100);
      await tester.pump(const Duration(seconds: 19));
      expect(repository.sent, [share(0)]);

      await tester.pump(const Duration(seconds: 1));
      expect(repository.sent, [share(0), share(100)]);
    });

    testSharing('at once when the 20 s are already over', (tester) async {
      await startSharing(tester);
      await tester.pump(const Duration(seconds: 60));
      await moveTo(tester, 50);

      expect(repository.sent, [share(0), share(50)]);
    });

    testSharing('keeps the last one with its answer and its time', (
      tester,
    ) async {
      SharedPosition? last() => switch (state()) {
        SharingOn(:final last) => last,
        SharingOff() => null,
      };
      repository.estimate = (distanceM: 850, eta: const Duration(minutes: 10));
      await notifier().start('event-1', TravelMode.walking);
      expect(last(), isNull);

      await moveTo(tester, 0);
      final first = SharedPosition(
        position: DevicePosition(
          latitude: FakeDeviceLocation.latitudeAt(0),
          longitude: -3,
          accuracyM: 8,
        ),
        estimate: repository.estimate,
        updatedAt: now,
      );
      expect(last(), first);

      // What could not be sent is not what the others see.
      repository.shareFailure = LocationFailure.network;
      await tester.pump(const Duration(seconds: 20));
      await moveTo(tester, 50);
      expect(last(), first);
    });

    testSharing('nothing before moving 30 m', (tester) async {
      await startSharing(tester);
      await tester.pump(const Duration(seconds: 60));
      await moveTo(tester, 29);
      expect(repository.sent, [share(0)]);

      await moveTo(tester, 31);
      expect(repository.sent, [share(0), share(31)]);
    });

    testSharing('one request at a time, however long it takes', (tester) async {
      await startSharing(tester);
      await tester.pump(const Duration(seconds: 20));
      repository.sharePending = Completer();
      await moveTo(tester, 50);
      await moveTo(tester, 100);
      await tester.pump(const Duration(seconds: 60));
      expect(repository.sent, [share(0), share(50)]);

      repository.sharePending!.complete();
      await tester.pump();
      expect(repository.sent, [share(0), share(50), share(100)]);
    });

    testSharing('again what failed, without waiting for another position', (
      tester,
    ) async {
      repository.shareFailure = LocationFailure.network;
      await notifier().start('event-1', TravelMode.walking);
      await moveTo(tester, 0);
      expect(state(), on(SharingPhase.locating));

      repository.shareFailure = null;
      await tester.pump(const Duration(seconds: 20));
      expect(repository.sent, [share(0), share(0)]);
      expect(state(), on(SharingPhase.sharing));
    });
  });

  group('when it cannot start', () {
    testSharing('says why', (tester) async {
      for (final (failure, reason) in [
        (DeviceLocationFailure.denied, SharingStopReason.permissionDenied),
        (
          DeviceLocationFailure.deniedForever,
          SharingStopReason.permissionDeniedForever,
        ),
        (DeviceLocationFailure.disabled, SharingStopReason.locationDisabled),
      ]) {
        device.failure = failure;
        await notifier().start('event-1', TravelMode.walking);

        expect(state(), SharingOff.because(reason, eventId: 'event-1'));
        expect(device.isOn, isFalse);
      }
    });

    testSharing('stopping while the permission is asked turns nothing on', (
      tester,
    ) async {
      device.pending = Completer();
      unawaited(notifier().start('event-1', TravelMode.walking));
      await tester.pump();
      expect(state(), on(SharingPhase.requesting));
      await notifier().stop('event-1');
      device.pending!.complete();
      await tester.pump();

      expect(state(), const SharingOff());
      expect(device.isOn, isFalse);
    });
  });

  group('stop', () {
    testSharing('turns the GPS off and deletes the position', (tester) async {
      await startSharing(tester);

      await notifier().stop('event-1');
      await tester.pump();

      expect(state(), const SharingOff());
      expect(device.isOn, isFalse);
      expect(repository.sent, [share(0), 'stop event-1']);
    });

    testSharing('deletes only after the request in progress', (tester) async {
      await notifier().start('event-1', TravelMode.walking);
      repository.sharePending = Completer();
      await moveTo(tester, 0);
      unawaited(notifier().stop('event-1'));
      await tester.pump();
      expect(repository.sent, [share(0)]);
      expect(state(), const SharingOff());

      repository.sharePending!.complete();
      await tester.pump();
      expect(repository.sent, [share(0), 'stop event-1']);
      expect(state(), const SharingOff());
    });

    testSharing('says that the position was not deleted, but stops', (
      tester,
    ) async {
      await startSharing(tester);
      repository.stopFailure = LocationFailure.network;

      await expectLater(
        notifier().stop('event-1'),
        throwsA(LocationFailure.network),
      );
      expect(state(), const SharingOff());
      expect(device.isOn, isFalse);
    });

    testSharing('deletes a position from before the app was closed', (
      tester,
    ) async {
      await notifier().stop('event-1');

      expect(repository.sent, ['stop event-1']);
    });

    testSharing('starting again waits until the position is deleted', (
      tester,
    ) async {
      await startSharing(tester);
      repository.stopPending = Completer();
      unawaited(notifier().stop('event-1'));
      await tester.pump();
      unawaited(notifier().start('event-1', TravelMode.walking));
      await tester.pump();
      expect(device.isOn, isFalse);

      repository.stopPending!.complete();
      await tester.pump();
      expect(device.isOn, isTrue);
    });
  });

  group('starting while it is sharing', () {
    testSharing('in the same event and mode changes nothing', (tester) async {
      await startSharing(tester);
      await notifier().start('event-1', TravelMode.walking);

      expect(state(), on(SharingPhase.sharing));
      expect(repository.sent, [share(0)]);
    });

    testSharing('in another event deletes the position of the first', (
      tester,
    ) async {
      await startSharing(tester);
      await notifier().start('event-2', TravelMode.walking);
      await moveTo(tester, 0);

      expect(state(), on(SharingPhase.sharing, eventId: 'event-2'));
      expect(repository.sent, [share(0), 'stop event-1', share(0)]);
    });

    testSharing('with another mode sends the position again', (tester) async {
      await startSharing(tester);
      await notifier().start('event-1', TravelMode.driving);
      await moveTo(tester, 0);

      expect(repository.sent, [share(0), share(0)]);
      expect(repository.travelModes.last, TravelMode.driving);
    });

    testSharing('does not go on if the first position cannot be deleted', (
      tester,
    ) async {
      await startSharing(tester);
      repository.stopFailure = LocationFailure.network;

      await expectLater(
        notifier().start('event-2', TravelMode.walking),
        throwsA(LocationFailure.network),
      );
      expect(state(), const SharingOff());
      expect(device.isOn, isFalse);
    });
  });

  group('stops on its own', () {
    testSharing('when the server rejects a position', (tester) async {
      await startSharing(tester);
      repository.shareFailure = LocationFailure.cannotShare;
      await moveTo(tester, 50);
      await tester.pump(const Duration(seconds: 20));

      expect(
        state(),
        const SharingOff.because(
          SharingStopReason.notAllowed,
          eventId: 'event-1',
        ),
      );
      expect(device.isOn, isFalse);
    });

    testSharing('when the server deletes the position', (tester) async {
      await startSharing(tester);
      repository.emit(LocationShared(testLocation(id: 'location-2')));
      await tester.pump();
      repository.emit(const LocationRemoved('location-2'));
      await tester.pump();
      expect(state(), on(SharingPhase.sharing), reason: 'someone else left');

      repository.emit(LocationShared(testLocation(userId: testUser.id)));
      await tester.pump();
      repository.emit(const LocationRemoved('location-1'));
      await tester.pump();
      expect(
        state(),
        const SharingOff.because(
          SharingStopReason.notAllowed,
          eventId: 'event-1',
        ),
      );
      expect(device.isOn, isFalse);
    });

    testSharing('also after leaving the screen that showed it', (tester) async {
      final screen = container.listen(sharingProvider, (_, _) {});
      await startSharing(tester);
      repository.emit(LocationShared(testLocation(userId: testUser.id)));
      await tester.pump();
      screen.close();
      await tester.pump();

      repository.emit(const LocationRemoved('location-1'));
      await tester.pump();

      expect(device.isOn, isFalse);
    });

    testSharing('not because of a position deleted before it started', (
      tester,
    ) async {
      repository.locations['event-1'] = [testLocation(userId: testUser.id)];
      container.listen(liveLocationsProvider('event-1'), (_, _) {});
      await tester.pump();
      await notifier().start('event-1', TravelMode.walking);

      // Someone else moves: the old position is still in the new list.
      repository.emit(LocationShared(testLocation(id: 'location-2')));
      await tester.pump();
      repository.emit(const LocationRemoved('location-1'));
      await tester.pump();

      expect(state(), on(SharingPhase.locating));
    });

    testSharing('when the permission or the location is turned off', (
      tester,
    ) async {
      await startSharing(tester);
      device.fail(DeviceLocationFailure.disabled);
      await tester.pump();

      expect(
        state(),
        const SharingOff.because(
          SharingStopReason.locationDisabled,
          eventId: 'event-1',
        ),
      );
      expect(device.isOn, isFalse);
      expect(repository.sent, [share(0), 'stop event-1']);
    });

    testSharing('when the session ends', (tester) async {
      final screen = container.listen(sharingProvider, (_, _) {});
      await startSharing(tester);
      screen.close();
      await tester.pump();
      auth.emit(null);
      // Riverpod updates the providers that depend on others in a timer.
      await tester.pump(const Duration(milliseconds: 1));

      expect(state(), const SharingOff());
      expect(device.isOn, isFalse);
    });
  });

  group('in the background, on the web', () {
    testSharing('reads and sends nothing, and keeps the position', (
      tester,
    ) async {
      await startSharing(tester);
      await moveTo(tester, 50);
      await hide(tester);
      expect(state(), on(SharingPhase.paused));
      expect(device.isOn, isFalse);

      await tester.pump(const Duration(seconds: 60));
      expect(repository.sent, [share(0)]);
    });

    testSharing('goes on when the app returns', (tester) async {
      await startSharing(tester);
      await moveTo(tester, 50);
      await hide(tester);
      await tester.pump(const Duration(seconds: 60));
      await show(tester);

      expect(state(), on(SharingPhase.sharing));
      expect(device.isOn, isTrue);
      expect(repository.sent, [share(0), share(50)]);
    });

    testSharing('a system dialog on top does not pause it', (tester) async {
      await startSharing(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();

      expect(state(), on(SharingPhase.sharing));
      expect(device.isOn, isTrue);
    });

    testSharing('does not turn the GPS on if it was hidden while starting', (
      tester,
    ) async {
      device.pending = Completer();
      unawaited(notifier().start('event-1', TravelMode.walking));
      await hide(tester);
      device.pending!.complete();
      await tester.pump();
      expect(state(), on(SharingPhase.paused));
      expect(device.isOn, isFalse);

      await show(tester);
      expect(state(), on(SharingPhase.locating));
      expect(device.isOn, isTrue);
    });
  });

  group('markArrived', () {
    testSharing('stops and keeps the last position', (tester) async {
      await startSharing(tester);
      await notifier().markArrived('event-1');
      await tester.pump();

      expect(state(), const SharingOff());
      expect(device.isOn, isFalse);
      expect(repository.sent, [share(0), 'arrive event-1']);
    });

    testSharing('waits for the request in progress and sends no other', (
      tester,
    ) async {
      await startSharing(tester);
      await tester.pump(const Duration(seconds: 20));
      repository.sharePending = Completer();
      await moveTo(tester, 50);
      final arrived = notifier().markArrived('event-1');
      await moveTo(tester, 100);
      await tester.pump(const Duration(seconds: 20));
      expect(repository.sent, [share(0), share(50)]);

      repository.sharePending!.complete();
      await tester.pump();
      await arrived;
      expect(repository.sent, [share(0), share(50), 'arrive event-1']);
    });

    testSharing('goes on sharing if it is too far', (tester) async {
      await startSharing(tester);
      repository.arriveFailure = LocationFailure.tooFar;

      await expectLater(
        notifier().markArrived('event-1'),
        throwsA(LocationFailure.tooFar),
      );
      expect(state(), on(SharingPhase.sharing));
      await moveTo(tester, 50);
      await tester.pump(const Duration(seconds: 20));
      expect(repository.sent.last, share(50));
    });

    testSharing('works with a position from before the app was closed', (
      tester,
    ) async {
      await notifier().markArrived('event-1');

      expect(repository.sent, ['arrive event-1']);
      expect(state(), const SharingOff());
    });
  });

  group('stopToSignOut', () {
    testSharing('deletes the position', (tester) async {
      await startSharing(tester);
      await notifier().stopToSignOut();

      expect(repository.sent, [share(0), 'stop event-1']);
    });

    testSharing('does nothing when it is not sharing', (tester) async {
      await notifier().stopToSignOut();

      expect(repository.sent, isEmpty);
    });

    testSharing('never fails nor waits more than 5 s', (tester) async {
      await startSharing(tester);
      repository.stopFailure = LocationFailure.network;
      await expectLater(notifier().stopToSignOut(), completes);

      repository
        ..stopFailure = null
        ..stopPending = Completer();
      await notifier().start('event-1', TravelMode.walking);
      var done = false;
      unawaited(notifier().stopToSignOut().then((_) => done = true));
      await tester.pump(const Duration(seconds: 4));
      expect(done, isFalse);
      await tester.pump(const Duration(seconds: 1));
      expect(done, isTrue);
    });
  });

  group('in the background, on Android and iOS', () {
    setUp(() => inBackground = true);

    testSharing('goes on reading and sending', (tester) async {
      await startSharing(tester);
      await hide(tester);
      await moveTo(tester, 50);
      await tester.pump(SharingNotifier.minInterval);
      await moveTo(tester, 100);
      await tester.pump(SharingNotifier.minInterval);

      expect(state(), on(SharingPhase.sharing));
      expect(device.isOn, isTrue);
      expect(repository.sent, [share(0), share(50), share(100)]);
    });

    testSharing('coming back changes nothing', (tester) async {
      await startSharing(tester);
      await hide(tester);
      await show(tester);

      expect(state(), on(SharingPhase.sharing));
      // The same reading all along: the GPS was not turned off and on.
      expect(device.modes, [TravelMode.walking]);
    });

    testSharing('starts also if it was hidden while starting', (tester) async {
      device.pending = Completer();
      unawaited(notifier().start('event-1', TravelMode.driving));
      await hide(tester);
      device.pending!.complete();
      await tester.pump();

      expect(device.isOn, isTrue);
      expect(device.modes, [TravelMode.driving]);
    });
  });

  testSharing('tells the device how the user travels', (tester) async {
    await notifier().start('event-1', TravelMode.cycling);
    await tester.pump();
    expect(device.modes, [TravelMode.cycling]);
  });
}
