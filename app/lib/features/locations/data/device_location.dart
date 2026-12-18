import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show Color;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:rumbo/features/locations/domain/device_location_failure.dart';
import 'package:rumbo/features/locations/domain/device_position.dart';
import 'package:rumbo/features/locations/domain/sharing_state.dart';
import 'package:rumbo/features/locations/domain/travel_mode.dart';

final deviceLocationProvider = Provider<DeviceLocation>(
  (ref) => DeviceLocation(GeolocatorPlatform.instance),
);

/// Whether the position can still be read and sent with the app in the
/// background (ADR-0007). Android and iOS can; a browser slows down or stops
/// a hidden tab.
final canShareInBackgroundProvider = Provider<bool>((ref) => !kIsWeb);

/// The position of the device, on Android, iOS and the web.
///
/// The only class that knows about the plugin: it returns [DevicePosition]
/// and throws [DeviceLocationFailure].
class DeviceLocation {
  DeviceLocation(this._geolocator);

  final GeolocatorPlatform _geolocator;

  /// Whether the user said no to the Location Accuracy of Google, on Android.
  bool _withoutGoogle = false;

  /// The filter by distance that counts is in `SharingNotifier`: the one of
  /// the plugin does nothing on the web. This shorter one only keeps Android
  /// and iOS from waking the app for every step.
  LocationSettings _settings(TravelMode travelMode) {
    const accuracy = LocationAccuracy.high;
    const distanceFilter = 10;
    if (kIsWeb) {
      return const LocationSettings(
        accuracy: accuracy,
        distanceFilter: distanceFilter,
      );
    }
    return switch (defaultTargetPlatform) {
      TargetPlatform.android => AndroidSettings(
        accuracy: accuracy,
        distanceFilter: distanceFilter,
        forceLocationManager: _withoutGoogle,
        // A foreground service: Android does not stop the app while it
        // shows this notification.
        foregroundNotificationConfig: const ForegroundNotificationConfig(
          notificationTitle: 'Compartiendo tu ubicación',
          notificationText: 'Hasta que pulses Parar en Rumbo',
          notificationChannelName: 'Ubicación en segundo plano',
          notificationIcon: AndroidResource(
            name: 'ic_notification',
            defType: 'drawable',
          ),
          color: Color(0xFFE65100),
          setOngoing: true,
        ),
      ),
      TargetPlatform.iOS => AppleSettings(
        accuracy: accuracy,
        distanceFilter: distanceFilter,
        activityType: switch (travelMode) {
          TravelMode.walking || TravelMode.cycling => ActivityType.fitness,
          TravelMode.driving => ActivityType.automotiveNavigation,
        },
        // Otherwise iOS stops the GPS when the user stands still for a
        // while, and does not turn it on again until the app is in front.
        pauseLocationUpdatesAutomatically: false,
        allowBackgroundLocationUpdates: true,
        // The blue mark in the status bar: the user always sees it.
        showBackgroundLocationIndicator: true,
      ),
      _ => const LocationSettings(
        accuracy: accuracy,
        distanceFilter: distanceFilter,
      ),
    };
  }

  /// Asks for permission to read the position while the app is in use, if it
  /// is not given yet. Throws a [DeviceLocationFailure] if it cannot be read.
  ///
  /// An approximate position is enough: that choice belongs to the user.
  Future<void> ensureAvailable() async {
    if (!await _geolocator.isLocationServiceEnabled()) {
      throw DeviceLocationFailure.disabled;
    }
    var permission = await _geolocator.checkPermission();
    if (!_isGranted(permission)) {
      // Also when the check says deniedForever: if it is still true, the
      // system answers without showing anything.
      try {
        permission = await _geolocator.requestPermission();
      } on Exception {
        // The question could not be shown, or was already on screen.
        throw DeviceLocationFailure.denied;
      }
    }
    if (permission == LocationPermission.deniedForever) {
      throw DeviceLocationFailure.deniedForever;
    }
    if (!_isGranted(permission)) throw DeviceLocationFailure.denied;
  }

  static bool _isGranted(LocationPermission permission) =>
      permission == LocationPermission.whileInUse ||
      permission == LocationPermission.always;

  /// Whether [openSettings] works: a browser does not let a page open its
  /// settings.
  bool get canOpenSettings => !kIsWeb;

  /// Opens the settings where the user can fix what stopped the sharing.
  Future<void> openSettings(SharingStopReason reason) =>
      reason == SharingStopReason.locationDisabled
      ? _geolocator.openLocationSettings()
      : _geolocator.openAppSettings();

  /// The positions of the device, as it moves: the first one as soon as it
  /// is known. The GPS is on while somebody listens.
  ///
  /// Emits a [DeviceLocationFailure] as an error if the permission is taken
  /// away or location is turned off. Being without signal for a while is not
  /// an error: the next position comes when there is one.
  ///
  /// On Android and iOS it goes on with the app in the background, with a
  /// notification or a mark in the status bar. [travelMode] helps iOS
  /// read the GPS.
  Stream<DevicePosition> positions({required TravelMode travelMode}) {
    StreamSubscription<Position>? reading;
    late final StreamController<DevicePosition> controller;

    void read() {
      reading = _geolocator
          .getPositionStream(locationSettings: _settings(travelMode))
          .listen(
            (position) => controller.add(
              DevicePosition(
                latitude: position.latitude,
                longitude: position.longitude,
                accuracyM: position.accuracy,
              ),
            ),
            onError: (Object error) async {
              switch (error) {
                case LocationServiceDisabledException():
                  if (!await _onlyGoogleIsOff()) {
                    controller.addError(DeviceLocationFailure.disabled);
                    return;
                  }
                  _withoutGoogle = true;
                  // The plugin gives the same stream until it is cancelled.
                  await reading?.cancel();
                  if (controller.hasListener) read();
                case PermissionDeniedException():
                  controller.addError(DeviceLocationFailure.denied);
              }
            },
          );
    }

    controller = StreamController(
      onListen: read,
      onCancel: () => reading?.cancel(),
    );
    return controller.stream;
  }

  /// On Android, the plugin reads the position through Google Play Services,
  /// which may offer to turn its Location Accuracy on. After a "no", the
  /// plugin says that location is off, but the GPS of the device still works:
  /// it can be read without Google, and without offering it again.
  Future<bool> _onlyGoogleIsOff() async =>
      !_withoutGoogle &&
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.android &&
      await _geolocator.isLocationServiceEnabled();
}
