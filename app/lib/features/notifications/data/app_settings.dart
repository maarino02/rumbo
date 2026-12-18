import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

/// Opens the settings of the app in the system, where its notifications can be
/// allowed, or `null` on the web: a page cannot open the settings of the
/// browser.
///
/// From the location plugin, which already has it: the page is the same for
/// every permission.
final openAppSettingsProvider = Provider<Future<void> Function()?>(
  (ref) => kIsWeb ? null : GeolocatorPlatform.instance.openAppSettings,
);
