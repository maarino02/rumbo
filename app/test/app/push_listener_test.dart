import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/app/push_listener.dart';
import 'package:rumbo/features/notifications/domain/push_message.dart';
import 'package:rumbo/features/notifications/presentation/notifications_notifier.dart';

import '../helpers/fake_auth_repository.dart';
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

  setUp(() {
    auth = FakeAuthRepository(user: testUser);
    push = FakePushMessaging(isSupported: true)..permission = true;
    settings = FakeNotificationSettingsStore()..choices[testUser.id] = true;
  });
  tearDown(() => auth.close());

  Future<void> open(WidgetTester tester, [String location = '/']) => pumpAppAt(
    tester,
    auth,
    events: FakeEventsRepository()..events = [testEvent(id: 'event-2')],
    push: push,
    notificationSettings: settings,
    location: location,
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
      push.taps.add('event-2');
      await tester.pumpAndSettle();
      expect(currentLocation(tester).path, '/events/event-2');
    }
  });

  testWidgets('without a session, the event opens after signing in', (
    tester,
  ) async {
    auth = FakeAuthRepository();
    push.initialEvent = 'event-2';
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
}
