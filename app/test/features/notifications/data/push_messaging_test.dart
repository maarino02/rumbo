import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:rumbo/core/config/firebase_config.dart';
import 'package:rumbo/features/notifications/data/push_messaging.dart';
import 'package:rumbo/features/notifications/domain/notifications_failure.dart';

class _MockMessaging extends Mock implements FirebaseMessaging {}

class _MockSettings extends Mock implements NotificationSettings {}

void main() {
  late _MockMessaging firebase;
  late StreamController<String> registered;
  late PushMessaging messaging;

  setUp(() {
    firebase = _MockMessaging();
    // Broadcast, like the one of the plugin: an event nobody listens to is
    // lost.
    registered = StreamController.broadcast(sync: true);
    addTearDown(registered.close);
    when(() => firebase.onRegistered).thenAnswer((_) => registered.stream);
    messaging = PushMessaging(() async => firebase);
  });

  void whenRegistering(Future<void> Function() answer) => when(
    () => firebase.register(
      vapidKey: FirebaseConfig.webVapidKey,
      serviceWorkerScriptPath: FirebaseConfig.webServiceWorkerPath,
    ),
  ).thenAnswer((_) => answer());

  test('register returns the id, even if it comes before the end', () async {
    whenRegistering(() async => registered.add('fid-1'));

    expect(await messaging.register(), 'fid-1');
  });

  testWidgets('register gives up if the id never comes', (tester) async {
    whenRegistering(() async {});
    Object? error;
    unawaited(
      messaging.register().then<void>((_) {}, onError: (Object e) => error = e),
    );

    await tester.pump(PushMessaging.timeout);
    expect(error, NotificationsFailure.network);
  });

  test('translates the errors of Firebase', () async {
    whenRegistering(
      () async => throw FirebaseException(plugin: 'messaging', code: 'x'),
    );

    await expectLater(
      messaging.register(),
      throwsA(NotificationsFailure.unknown),
    );
  });

  test('translates a failure to start Firebase', () async {
    messaging = PushMessaging(
      () async => throw FirebaseException(plugin: 'core', code: 'x'),
    );

    await expectLater(
      messaging.unregister(),
      throwsA(NotificationsFailure.unknown),
    );
  });

  for (final (status, granted) in [
    (AuthorizationStatus.authorized, true),
    (AuthorizationStatus.denied, false),
    (AuthorizationStatus.notDetermined, false),
  ]) {
    test('$status: permission $granted', () async {
      final settings = _MockSettings();
      when(() => settings.authorizationStatus).thenReturn(status);
      when(firebase.getNotificationSettings).thenAnswer((_) async => settings);
      when(() => firebase.requestPermission())
          .thenAnswer((_) async => settings);

      expect(await messaging.hasPermission(), granted);
      expect(await messaging.requestPermission(), granted);
    });
  }
}
