import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rumbo/core/config/firebase_config.dart';
import 'package:rumbo/features/notifications/data/browser_push_stub.dart'
    // The web file uses libraries that only exist when compiling for the web.
    if (dart.library.js_interop) 'package:rumbo/features/notifications/data/browser_push_web.dart';
import 'package:rumbo/features/notifications/domain/notifications_failure.dart';
import 'package:rumbo/features/notifications/domain/push_message.dart';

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
  /// The two streams are static in the plugin: they are parameters so that the
  /// tests can replace them.
  PushMessaging(
    this._connect, {
    Stream<RemoteMessage>? onMessage,
    Stream<RemoteMessage>? onMessageOpenedApp,
  }) : _onMessage = onMessage ?? FirebaseMessaging.onMessage,
       _onMessageOpenedApp =
           onMessageOpenedApp ?? FirebaseMessaging.onMessageOpenedApp;

  /// Firebase does not say how long it can take without a connection.
  static const timeout = Duration(seconds: 15);

  /// Starts Firebase the first time it is needed, so a device without
  /// notifications never contacts Google.
  final Future<FirebaseMessaging> Function() _connect;

  final Stream<RemoteMessage> _onMessage;
  final Stream<RemoteMessage> _onMessageOpenedApp;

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
    if (kIsWeb &&
        !await browserHasPushSubscription(
          FirebaseConfig.webServiceWorkerPath,
        )) {
      // Firebase remembers for a week that it is registered, without looking
      // at the subscription. If the browser deleted it, register() would give
      // an id that receives nothing: unregistering makes it forget.
      await messaging.unregister();
    }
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

  /// The notifications that arrive while the app is in front: the system does
  /// not show those.
  ///
  /// `async*` makes a function that returns a stream: `yield` sends one value
  /// (as in a Python generator) and `yield*` all the ones of another stream.
  Stream<PushMessage> received() async* {
    await _guard((_) async {});
    yield* _aboutEvents(_onMessage);
  }

  /// The notifications that the user taps, starting with the one that opened
  /// the app, if any.
  Stream<PushMessage> opened() async* {
    if (kIsWeb) {
      yield* browserOpened;
      return;
    }
    // Listened to before asking for the first one, so none is lost meanwhile.
    final later = StreamController<RemoteMessage>();
    final subscription = _onMessageOpenedApp.listen(later.add);
    try {
      final first = await _guard((messaging) => messaging.getInitialMessage());
      if (_toPushMessage(first) case final message?) yield message;
      // `yield*` and not a loop with `await for`, which would not notice that
      // nobody listens any more until the next message.
      yield* _aboutEvents(later.stream);
    } finally {
      await subscription.cancel();
    }
  }

  static Stream<PushMessage> _aboutEvents(Stream<RemoteMessage> messages) =>
      messages.map(_toPushMessage).where((m) => m != null).cast();

  /// `null` if it is not about an event, such as a test sent from the Firebase
  /// console.
  static PushMessage? _toPushMessage(RemoteMessage? message) =>
      switch (message?.data['event_id']) {
        final String eventId => PushMessage(
          eventId: eventId,
          kind: message?.data['kind'] as String?,
          repeatId: message?.data['repeat_id'] as String?,
          title: message?.notification?.title,
          body: message?.notification?.body,
        ),
        _ => null,
      };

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
