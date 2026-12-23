import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/app/push_listener.dart';
import 'package:rumbo/features/events/domain/event_failure.dart';
import 'package:rumbo/features/notifications/domain/notifications_failure.dart';
import 'package:rumbo/features/notifications/domain/push_message.dart';
import 'package:rumbo/features/notifications/presentation/notifications_notifier.dart';

import '../helpers/fake_auth_repository.dart';
import '../helpers/fake_chat_reads_repository.dart';
import '../helpers/fake_events_repository.dart';
import '../helpers/fake_notifications.dart';

const _message = PushMessage(
  eventId: 'event-2',
  title: 'Cena',
  body: 'Vota la fecha',
);

void main() {
  late FakeAuthRepository auth;
  late FakePushMessaging push;
  late FakeNotificationSettingsStore settings;
  late FakeChatReadsRepository reads;
  late FakeEventsRepository events;

  setUp(() {
    events = FakeEventsRepository()..events = [testEvent(id: 'event-2')];
    auth = FakeAuthRepository(user: testUser);
    push = FakePushMessaging(isSupported: true)..permission = true;
    settings = FakeNotificationSettingsStore()..choices[testUser.id] = true;
    reads = FakeChatReadsRepository();
  });
  tearDown(() => auth.close());

  Future<void> open(WidgetTester tester, [String location = '/']) => pumpAppAt(
    tester,
    auth,
    events: events,
    push: push,
    notificationSettings: settings,
    chatReads: reads,
    location: location,
  );

  const chatMessage = PushMessage(
    eventId: 'event-2',
    kind: 'chat_message',
    title: 'Cena',
    body: 'Mensajes nuevos en el chat',
  );

  testWidgets('shows what arrives while the app is open, and opens it', (
    tester,
  ) async {
    await open(tester);
    push.incoming.add(_message);
    await tester.pumpAndSettle();
    expect(find.text('Cena: Vota la fecha'), findsOneWidget);

    await tester.tap(find.text('Ver'));
    await tester.pumpAndSettle();
    expect(currentLocation(tester).path, '/events/event-2');
  });

  testWidgets('the message goes away on its own', (tester) async {
    await open(tester);
    push.incoming.add(_message);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();

    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('says nothing in the screen of the same event', (tester) async {
    await open(tester, '/events/event-2');
    push.incoming.add(_message);
    await tester.pumpAndSettle();

    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('a tap opens the event, also twice', (tester) async {
    await open(tester);
    for (var i = 0; i < 2; i++) {
      await goTo(tester, '/');
      push.taps.add(const PushMessage(eventId: 'event-2'));
      await tester.pumpAndSettle();
      expect(currentLocation(tester).path, '/events/event-2');
    }
  });

  testWidgets('a tap on new messages opens the chat', (tester) async {
    await open(tester);
    push.taps.add(chatMessage);
    await tester.pumpAndSettle();
    expect(currentLocation(tester).path, '/events/event-2/chat');
  });

  testWidgets('new messages say nothing in that chat', (tester) async {
    await open(tester, '/events/event-2/chat');
    push.incoming.add(chatMessage);
    await tester.pumpAndSettle();

    expect(find.byType(SnackBar), findsNothing);
  });

  group('a repetition', () {
    const repeated = PushMessage(
      eventId: 'event-2',
      kind: 'event_repeated',
      repeatId: 'event-3',
      title: 'Cena',
      body: 'Se repite. ¿Te apuntas?',
    );

    setUp(() {
      events
        ..repeatCodes['event-3'] = 'code-3'
        ..invites['code-3'] = testEvent(id: 'event-3', organizerId: 'user-2');
    });

    testWidgets('a tap opens the invitation to the new event', (tester) async {
      await open(tester);
      push.taps.add(repeated);
      await tester.pumpAndSettle();

      expect(currentLocation(tester).toString(), '/invite?code=code-3');
      // It does not join on its own: the user decides.
      expect(events.joined, isEmpty);
    });

    testWidgets('it is told also in the screen of the old event', (
      tester,
    ) async {
      await open(tester, '/events/event-2');
      push.incoming.add(repeated);
      await tester.pumpAndSettle();
      expect(find.text('Cena: Se repite. ¿Te apuntas?'), findsOneWidget);

      await tester.tap(find.text('Ver'));
      await tester.pumpAndSettle();
      expect(currentLocation(tester).toString(), '/invite?code=code-3');
    });

    testWidgets('a cancelled one is no longer there', (tester) async {
      events.repeatCodes.clear();
      await open(tester);
      push.taps.add(repeated);
      await tester.pumpAndSettle();

      expect(currentLocation(tester).path, '/join/event-3');
      expect(
        find.text(
          'Esta quedada ya no está disponible. Puede que la hayan cancelado.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('a failure can be retried', (tester) async {
      events.failure = EventFailure.network;
      await open(tester);
      push.taps.add(repeated);
      await tester.pumpAndSettle();
      expect(find.text('Reintentar'), findsOneWidget);

      events.failure = null;
      await tester.tap(find.text('Reintentar'));
      await tester.pumpAndSettle();
      expect(currentLocation(tester).toString(), '/invite?code=code-3');
    });
  });

  testWidgets('new messages load the unread numbers again', (tester) async {
    await open(tester);
    reads.calls.clear();
    push.incoming.add(chatMessage);
    await tester.pumpAndSettle();
    expect(reads.calls, ['counts']);

    await tester.tap(find.text('Ver'));
    await tester.pumpAndSettle();
    expect(currentLocation(tester).path, '/events/event-2/chat');
  });

  testWidgets('without a session, the event opens after signing in', (
    tester,
  ) async {
    auth = FakeAuthRepository();
    push.initialMessage = const PushMessage(eventId: 'event-2');
    await open(tester);
    expect(currentLocation(tester).path, '/login');

    auth.emit(testUser);
    await tester.pumpAndSettle();
    expect(currentLocation(tester).path, '/events/event-2');
  });

  testWidgets('listens only while the notifications are on', (tester) async {
    settings.choices.clear();
    await open(tester, '/profile');
    expect(push.incoming.hasListener, isFalse);

    Future<void> tapSwitch() async {
      await tester.ensureVisible(find.byType(SwitchListTile));
      await tester.tap(find.byType(SwitchListTile));
      await tester.pumpAndSettle();
    }

    await tapSwitch();
    expect(push.incoming.hasListener, isTrue);
    expect(push.taps.hasListener, isTrue);
    await tapSwitch();
    expect(push.incoming.hasListener, isFalse);
    expect(push.taps.hasListener, isFalse);
  });

  testWidgets('shows each message once, also after checking again whether '
      'they are on', (tester) async {
    await open(tester);
    ProviderScope.containerOf(tester.element(find.byType(PushListener)))
        .invalidate(notificationsProvider);
    await tester.pumpAndSettle();
    push.incoming.add(_message);
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();

    // A second one would have waited for the first to go away.
    expect(find.byType(SnackBar), findsNothing);
  });

  group('marks as seen', () {
    late FakeNotificationsRepository notifications;

    Future<void> openAt(WidgetTester tester, String location) => pumpAppAt(
      tester,
      auth,
      events: FakeEventsRepository()..events = [testEvent(id: 'event-2')],
      push: push,
      notificationSettings: settings,
      notifications: notifications = FakeNotificationsRepository(),
      location: location,
    );

    testWidgets('the event on screen, once while the user stays in it', (
      tester,
    ) async {
      await openAt(tester, '/events/event-2');
      await goTo(tester, '/events/event-2/live', settle: false);
      await goTo(tester, '/events/event-2');
      expect(notifications.marked, ['event event-2']);

      await goTo(tester, '/');
      await goTo(tester, '/events/event-2');
      expect(notifications.marked, ['event event-2', 'event event-2']);
    });

    testWidgets('the event the app starts on, as from an address', (
      tester,
    ) async {
      tester.binding.platformDispatcher.defaultRouteNameTestValue =
          '/events/event-2';
      addTearDown(
        tester.binding.platformDispatcher.clearDefaultRouteNameTestValue,
      );
      await tester.pumpWidget(
        appWith(
          auth,
          events: FakeEventsRepository()..events = [testEvent(id: 'event-2')],
          notifications: notifications = FakeNotificationsRepository(),
        ),
      );
      await tester.pumpAndSettle();

      expect(currentLocation(tester).path, '/events/event-2');
      expect(notifications.marked, ['event event-2']);
    });

    testWidgets('also where there is no push', (tester) async {
      push.isSupported = false;
      await openAt(tester, '/events/event-2');
      expect(notifications.marked, ['event event-2']);
    });

    testWidgets('nothing on other screens', (tester) async {
      await openAt(tester, '/events/new');
      await goTo(tester, '/profile');
      expect(notifications.marked, isEmpty);
    });

    testWidgets('a failure goes unnoticed', (tester) async {
      await openAt(tester, '/');
      notifications.failure = NotificationsFailure.network;
      await goTo(tester, '/events/event-2');
      expect(notifications.marked, ['event event-2']);
      expect(tester.takeException(), isNull);
    });
  });
}
