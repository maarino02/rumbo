import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:rumbo/core/config/firebase_config.dart';
import 'package:rumbo/features/notifications/data/push_messaging.dart';
import 'package:rumbo/features/notifications/domain/notifications_failure.dart';
import 'package:rumbo/features/notifications/domain/push_message.dart';

class _MockMessaging extends Mock implements FirebaseMessaging {}

class _MockSettings extends Mock implements NotificationSettings {}

void main() {
  late _MockMessaging firebase;
  late StreamController<String> registered;
  late StreamController<RemoteMessage> received;
  late StreamController<RemoteMessage> opened;
  late PushMessaging messaging;

  setUp(() {
    firebase = _MockMessaging();
    // Broadcast, like the one of the plugin: an event nobody listens to is
    // lost.
    registered = StreamController.broadcast(sync: true);
    addTearDown(registered.close);
    when(() => firebase.onRegistered).thenAnswer((_) => registered.stream);
    received = StreamController.broadcast(sync: true);
    addTearDown(received.close);
    opened = StreamController.broadcast(sync: true);
    addTearDown(opened.close);
    messaging = PushMessaging(
      () async => firebase,
      onMessage: received.stream,
      onMessageOpenedApp: opened.stream,
    );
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

  RemoteMessage about(
    String eventId, {
    String kind = 'poll_opened',
    String? repeatId,
  }) => RemoteMessage(
    data: {'event_id': eventId, 'kind': kind, 'repeat_id': ?repeatId},
    notification: const RemoteNotification(title: 'Cena', body: 'Vota'),
  );

  test('received gives the messages about events, and no others', () async {
    final messages = <PushMessage>[];
    final subscription = messaging.received().listen(messages.add);
    addTearDown(subscription.cancel);
    await pumpEventQueue();
    received
      ..add(const RemoteMessage())
      ..add(about('event-1'));
    await pumpEventQueue();

    expect(messages.single.eventId, 'event-1');
    expect(messages.single.kind, 'poll_opened');
    expect(messages.single.title, 'Cena');
    expect(messages.single.body, 'Vota');
  });

  test('opened starts with the one that opened the app, and loses none '
      'meanwhile', () async {
    final initial = Completer<RemoteMessage?>();
    when(firebase.getInitialMessage).thenAnswer((_) => initial.future);
    final messages = <PushMessage>[];
    final subscription = messaging.opened().listen(messages.add);
    await pumpEventQueue();
    opened.add(about('event-2', kind: 'chat_message'));
    initial.complete(about('event-1'));
    await pumpEventQueue();
    opened.add(about('event-3', kind: 'event_repeated', repeatId: 'event-4'));
    await pumpEventQueue();

    expect(messages.map((m) => m.eventId), ['event-1', 'event-2', 'event-3']);
    expect(messages.map((m) => m.route), [
      '/events/event-1',
      '/events/event-2/chat',
      '/join/event-4',
    ]);
    await subscription.cancel();
    expect(opened.hasListener, isFalse);
  });
}
