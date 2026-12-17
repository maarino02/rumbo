import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rumbo/core/config/firebase_config.dart';
import 'package:rumbo/features/notifications/data/browser_push_stub.dart'
    // The web file uses libraries that only exist when compiling for the web.
    if (dart.library.js_interop) 'package:rumbo/features/notifications/data/browser_push_web.dart';
import 'package:rumbo/features/notifications/domain/notifications_failure.dart';

final pushMessagingProvider = Provider<PushMessaging>(
  (ref) => PushMessaging(() async {
    await FirebaseConfig.initialize();
    return FirebaseMessaging.instance;
  }),
);

/// Firebase Cloud Messaging on this device.
///
/// The only class that knows about the plugin: it throws
/// [NotificationsFailure].
class PushMessaging {
  PushMessaging(this._connect);

  /// Firebase does not say how long it can take without a connection.
  static const timeout = Duration(seconds: 15);

  /// Starts Firebase the first time it is needed, so a device without
  /// notifications never contacts Google.
  final Future<FirebaseMessaging> Function() _connect;

  /// Whether this device can receive push notifications at all.
  bool get isSupported =>
      FirebaseConfig.isSupported && (!kIsWeb || browserSupportsPush);

  /// Whether the user lets the app show notifications. Asks nothing.
  Future<bool> hasPermission() async {
    if (kIsWeb) return browserAllowsNotifications;
    return _guard((messaging) async {
      final settings = await messaging.getNotificationSettings();
      return _isGranted(settings);
    });
  }

  /// Asks for permission to show notifications, if it is not given yet, and
  /// returns whether the app has it. Without a limit of time: the user may
  /// take a while to answer.
  Future<bool> requestPermission() async {
    if (kIsWeb) return askBrowserForNotifications();
    return _guard((messaging) async {
      final settings = await messaging.requestPermission();
      return _isGranted(settings);
    }, limit: null);
  }

  static bool _isGranted(NotificationSettings settings) =>
      settings.authorizationStatus == AuthorizationStatus.authorized;

  /// Registers this device and returns its Firebase Installation ID, the
  /// address of its notifications. Registering again is harmless.
  Future<String> register() => _guard((messaging) async {
    // The id does not come as the result of register() but as an event of a
    // stream, so it has to be listening before asking.
    final id = messaging.onRegistered.first;
    // If register() fails nobody waits for the id any more, and an error of
    // its own would be reported as unhandled.
    id.ignore();
    await messaging.register(
      // The web needs both; Android ignores them.
      vapidKey: FirebaseConfig.webVapidKey,
      serviceWorkerScriptPath: FirebaseConfig.webServiceWorkerPath,
    );
    return id;
  });

  /// Stops receiving notifications on this device. It needs no session: from
  /// then on, Firebase rejects what is sent to it.
  Future<void> unregister() => _guard((messaging) => messaging.unregister());

  Future<T> _guard<T>(
    Future<T> Function(FirebaseMessaging messaging) action, {
    Duration? limit = timeout,
  }) async {
    try {
      final result = _connect().then(action);
      return await (limit == null ? result : result.timeout(limit));
    } on TimeoutException catch (_, stackTrace) {
      Error.throwWithStackTrace(NotificationsFailure.network, stackTrace);
    } on Exception catch (_, stackTrace) {
      Error.throwWithStackTrace(NotificationsFailure.unknown, stackTrace);
    }
  }
}
