import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:mocktail/mocktail.dart';
import 'package:rumbo/features/locations/data/device_location.dart';
import 'package:rumbo/features/locations/domain/device_location_failure.dart';
import 'package:rumbo/features/locations/domain/device_position.dart';
import 'package:rumbo/features/locations/domain/sharing_state.dart';
import 'package:rumbo/features/locations/domain/travel_mode.dart';

class _MockGeolocator extends Mock implements GeolocatorPlatform {}

Position _position(double latitude) => Position(
  latitude: latitude,
  longitude: -3,
  accuracy: 8,
  timestamp: DateTime.utc(2027),
  altitude: 0,
  altitudeAccuracy: 0,
  heading: 0,
  headingAccuracy: 0,
  speed: 0,
  speedAccuracy: 0,
);

void main() {
  late _MockGeolocator geolocator;
  late DeviceLocation device;

  setUp(() {
    geolocator = _MockGeolocator();
    device = DeviceLocation(geolocator);
  });

  group('ensureAvailable', () {
    void permissions({
      required LocationPermission now,
      LocationPermission? answer,
      bool enabled = true,
    }) {
      when(geolocator.isLocationServiceEnabled)
          .thenAnswer((_) async => enabled);
      when(geolocator.checkPermission).thenAnswer((_) async => now);
      if (answer != null) {
        when(geolocator.requestPermission).thenAnswer((_) async => answer);
      }
    }

    test('does not ask when the permission is already given', () async {
      permissions(now: LocationPermission.whileInUse);

      await device.ensureAvailable();

      verifyNever(geolocator.requestPermission);
    });

    test('asks when it is not, and accepts a yes', () async {
      for (final now in [
        LocationPermission.denied,
        // The user may have changed it in the settings since.
        LocationPermission.deniedForever,
      ]) {
        permissions(now: now, answer: LocationPermission.whileInUse);

        await expectLater(device.ensureAvailable(), completes);
      }
    });

    test('tells a no from a no forever', () async {
      permissions(
        now: LocationPermission.denied,
        answer: LocationPermission.denied,
      );
      await expectLater(
        device.ensureAvailable(),
        throwsA(DeviceLocationFailure.denied),
      );

      permissions(
        now: LocationPermission.denied,
        answer: LocationPermission.deniedForever,
      );
      await expectLater(
        device.ensureAvailable(),
        throwsA(DeviceLocationFailure.deniedForever),
      );
    });

    test('a question that cannot be shown is a no', () {
      permissions(now: LocationPermission.denied);
      when(geolocator.requestPermission)
          .thenThrow(const PermissionRequestInProgressException('busy'));

      expect(device.ensureAvailable(), throwsA(DeviceLocationFailure.denied));
    });

    test('fails when location is turned off', () {
      permissions(now: LocationPermission.whileInUse, enabled: false);

      expect(device.ensureAvailable(), throwsA(DeviceLocationFailure.disabled));
    });
  });

  test('openSettings opens the ones that fix the problem', () async {
    when(geolocator.openLocationSettings).thenAnswer((_) async => true);
    when(geolocator.openAppSettings).thenAnswer((_) async => true);

    await device.openSettings(SharingStopReason.locationDisabled);
    verify(geolocator.openLocationSettings).called(1);
    verifyNever(geolocator.openAppSettings);

    await device.openSettings(SharingStopReason.permissionDeniedForever);
    verify(geolocator.openAppSettings).called(1);
  });

  group('positions', () {
    /// The settings of every stream asked for, in order.
    late List<LocationSettings?> asked;

    /// Gives [stream], and then [second] if it is asked for another one.
    void serve(
      Stream<Position> stream, {
      Stream<Position>? second,
      bool enabled = false,
    }) {
      asked = [];
      when(geolocator.isLocationServiceEnabled)
          .thenAnswer((_) async => enabled);
      when(
        () => geolocator.getPositionStream(
          locationSettings: any(named: 'locationSettings'),
        ),
      ).thenAnswer((call) {
        asked.add(call.namedArguments[#locationSettings] as LocationSettings?);
        return asked.length == 1 ? stream : second!;
      });
    }

    test('translates what the plugin reads', () {
      serve(Stream.value(_position(40.5)));

      expect(
        device.positions(travelMode: TravelMode.walking),
        emits(
          const DevicePosition(latitude: 40.5, longitude: -3, accuracyM: 8),
        ),
      );
    });

    test('translates the failures that need the user', () async {
      for (final (error, failure) in [
        (
          const LocationServiceDisabledException(),
          DeviceLocationFailure.disabled,
        ),
        (const PermissionDeniedException('no'), DeviceLocationFailure.denied),
      ]) {
        serve(Stream.error(error));

        await expectLater(
          device.positions(travelMode: TravelMode.walking),
          emitsError(failure),
        );
      }
    });

    test('goes on after losing the signal', () {
      serve(
        Stream.multi(
          (controller) => controller
            ..addError(const PositionUpdateException('no signal'))
            ..add(_position(40.5))
            ..close(),
        ),
      );

      expect(
        device.positions(travelMode: TravelMode.walking),
        emitsInOrder([
          const DevicePosition(latitude: 40.5, longitude: -3, accuracyM: 8),
        ]),
      );
    });

    test('reads the GPS without Google after a no to its accuracy', () async {
      serve(
        Stream.error(const LocationServiceDisabledException()),
        second: Stream.multi(
          (controller) => controller
            ..add(_position(40.5))
            ..close(),
        ),
        enabled: true,
      );

      expect(
        await device.positions(travelMode: TravelMode.walking).first,
        const DevicePosition(latitude: 40.5, longitude: -3, accuracyM: 8),
      );
      expect((asked.first! as AndroidSettings).forceLocationManager, isFalse);
      expect((asked.last! as AndroidSettings).forceLocationManager, isTrue);
      expect(asked, hasLength(2));

      // Not offered again: the next stream is without Google from the start.
      await device.positions(travelMode: TravelMode.walking).first;
      expect((asked.last! as AndroidSettings).forceLocationManager, isTrue);
      expect(asked, hasLength(3));
    });

    test('turns the GPS off when nobody listens', () async {
      final source = StreamController<Position>();
      serve(source.stream);
      final reading = device
          .positions(travelMode: TravelMode.walking)
          .listen((_) {});
      expect(source.hasListener, isTrue);

      await reading.cancel();
      expect(source.hasListener, isFalse);
    });

    group('in the background', () {
      tearDown(() => debugDefaultTargetPlatformOverride = null);

      test('on Android, with the notification of a foreground service', () {
        serve(const Stream.empty());
        device.positions(travelMode: TravelMode.walking).listen((_) {});

        final settings = asked.single! as AndroidSettings;
        final notification = settings.foregroundNotificationConfig!;
        expect(notification.notificationTitle, 'Compartiendo tu ubicación');
        expect(notification.notificationIcon.name, 'ic_notification');
        expect(notification.setOngoing, isTrue);
        // No wake lock: the readings of the GPS wake the app (ADR-0007).
        expect(notification.enableWakeLock, isFalse);
      });

      test('on iOS, with the mark in the status bar and the travel mode', () {
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        serve(const Stream.empty(), second: const Stream.empty());
        for (final mode in TravelMode.values) {
          device.positions(travelMode: mode).listen((_) {});
        }

        final settings = asked.cast<AppleSettings>();
        expect(settings.map((s) => s.activityType), [
          ActivityType.fitness,
          ActivityType.fitness,
          ActivityType.automotiveNavigation,
        ]);
        for (final s in settings) {
          expect(s.allowBackgroundLocationUpdates, isTrue);
          expect(s.showBackgroundLocationIndicator, isTrue);
          expect(s.pauseLocationUpdatesAutomatically, isFalse);
        }
      });
    });
  });
}
