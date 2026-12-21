import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/features/locations/data/device_location.dart';
import 'package:rumbo/features/locations/domain/device_location_failure.dart';
import 'package:rumbo/features/locations/domain/device_position.dart';
import 'package:rumbo/features/locations/domain/sharing_state.dart';
import 'package:rumbo/features/locations/domain/travel_mode.dart';

/// A GPS the test moves with [moveTo].
class FakeDeviceLocation extends Fake implements DeviceLocation {
  /// When set, the position is not available.
  DeviceLocationFailure? failure;

  /// When set, the question about the permission waits for it.
  Completer<void>? pending;

  StreamController<DevicePosition>? _positions;

  @override
  bool canOpenSettings = true;

  /// What [openSettings] was called for, in order.
  final settingsOpened = <SharingStopReason>[];

  @override
  Future<void> openSettings(SharingStopReason reason) async =>
      settingsOpened.add(reason);

  /// Whether somebody is reading the position.
  bool get isOn => _positions != null;

  /// The travel mode of each [positions] asked for, in order.
  final modes = <TravelMode>[];

  @override
  Future<void> ensureAvailable() async {
    await pending?.future;
    if (failure case final failure?) throw failure;
  }

  @override
  Stream<DevicePosition> positions({required TravelMode travelMode}) {
    modes.add(travelMode);
    final controller = StreamController<DevicePosition>();
    controller
      ..onListen = () {
        _positions = controller;
      }
      ..onCancel = () {
        if (identical(_positions, controller)) _positions = null;
      };
    return controller.stream;
  }

  /// The device is now [metres] north of the latitude 40.
  void moveTo(double metres) => _positions!.add(
    DevicePosition(latitude: latitudeAt(metres), longitude: -3, accuracyM: 8),
  );

  /// The permission or the location of the device is turned off.
  void fail(DeviceLocationFailure failure) => _positions!.addError(failure);

  static double latitudeAt(double metres) => 40 + metres / 111319.49;
}
