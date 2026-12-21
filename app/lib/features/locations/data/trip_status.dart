import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rumbo/features/locations/data/device_location.dart';
import 'package:rumbo/features/locations/domain/trip_content.dart';

final tripStatusProvider = Provider<TripStatus>(
  (ref) => ref.watch(canShareInBackgroundProvider)
      ? const ChannelTripStatus()
      : const NoTripStatus(),
);

/// The trip of the user outside the app (ADR-0007): on Android, the
/// notification of the service that keeps the position being shared; on iOS, a
/// Live Activity.
///
/// `abstract interface`: it only says what can be done, and each platform
/// does it in its own class.
///
/// No method ever fails: sharing the position matters more than showing it.
abstract interface class TripStatus {
  /// The trip starts: the app is in front, and has permission to read the
  /// position, but nobody sees it yet.
  Future<void> start(TripContent content);

  /// Another position was shared.
  Future<void> update(TripContent content);

  /// The trip is over: nothing about it stays outside the app.
  Future<void> end();
}

/// For the platforms with nothing to show, like the web.
class NoTripStatus implements TripStatus {
  const NoTripStatus();

  @override
  Future<void> start(TripContent content) async {}

  @override
  Future<void> update(TripContent content) async {}

  @override
  Future<void> end() async {}
}

/// Asks the native code to show it. A `MethodChannel` sends the name of a
/// method and its arguments to the other side, which looks them up by name:
/// the compiler checks nothing, so both sides must match (`TripNotification`
/// in Kotlin, `TripActivityChannel` in Swift).
class ChannelTripStatus implements TripStatus {
  const ChannelTripStatus();

  @visibleForTesting
  static const channel = MethodChannel('io.github.maarino02.rumbo/trip');

  @override
  Future<void> start(TripContent content) => _call('start', content);

  @override
  Future<void> update(TripContent content) => _call('update', content);

  @override
  Future<void> end() => _call('end');

  Future<void> _call(String method, [TripContent? content]) async {
    try {
      await channel.invokeMethod<void>(
        method,
        content == null
            ? null
            : {
                'title': content.title,
                'text': content.text,
                'shortText': content.shortText,
                'updatedAt': content.updatedAt.millisecondsSinceEpoch,
                'link': content.link.toString(),
              },
      );
    } on PlatformException catch (error) {
      debugPrint('The trip could not be shown ($method): ${error.code}');
    } on MissingPluginException {
      debugPrint('The trip could not be shown ($method): no native code');
    }
  }
}
