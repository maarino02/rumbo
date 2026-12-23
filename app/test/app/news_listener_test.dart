import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/core/clock_provider.dart';
import 'package:rumbo/features/notifications/domain/notifications_failure.dart';
import 'package:rumbo/features/notifications/domain/unseen_notification.dart';

import '../helpers/fake_auth_repository.dart';
import '../helpers/fake_events_repository.dart';
import '../helpers/fake_notifications.dart';

final _now = DateTime.utc(2027, 1, 15, 19);

UnseenNotification _news(
  String id, {
  String eventId = 'event-2',
  String eventTitle = 'Cena',
  NotificationKind kind = NotificationKind.memberJoined,
  bool pollClosed = false,
  DateTime? eventStartsAt,
  Duration age = const Duration(hours: 1),
  String? repeatId,
}) => UnseenNotification(
  id: id,
  eventId: eventId,
  eventTitle: eventTitle,
  kind: kind,
  createdAt: _now.subtract(age),
  pollClosed: pollClosed,
  eventStartsAt: eventStartsAt,
  actorName: 'Luis',
  repeatId: repeatId,
);

void main() {
  late FakeAuthRepository auth;
  late FakePushMessaging push;
  late FakeNotificationsRepository notifications;
  late FakeEventsRepository events;

  setUp(() {
    events = FakeEventsRepository()
      ..events = [
        testEvent(id: 'event-2'),
        testEvent(id: 'event-3', title: 'Playa'),
      ];
    auth = FakeAuthRepository(user: testUser);
    // No push: the devices this is for.
    push = FakePushMessaging();
    notifications = FakeNotificationsRepository();
  });
  tearDown(() => auth.close());

  Future<void> open(WidgetTester tester, [String location = '/']) => pumpAppAt(
    tester,
    auth,
    events: events,
    push: push,
    notifications: notifications,
    overrides: [clockProvider.overrideWithValue(() => _now)],
    location: location,
  );

  Future<void> comeBack(WidgetTester tester) async {
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pumpAndSettle();
  }

  testWidgets('one piece of news shows its text and opens its event', (
    tester,
  ) async {
    notifications.unseen = [_news('n-1')];
    await open(tester);

    expect(find.text('Cena: Luis se ha unido'), findsOneWidget);
    expect(notifications.marked, ['seen n-1']);
    await tester.tap(find.text('Ver'));
    await tester.pumpAndSettle();
    expect(currentLocation(tester).path, '/events/event-2');
  });

  testWidgets('several show a count and a list, newest first', (tester) async {
    notifications.unseen = [
      _news('n-1', age: const Duration(hours: 2)),
      _news(
        'n-2',
        eventId: 'event-3',
        eventTitle: 'Playa',
        kind: NotificationKind.pollOpened,
      ),
    ];
    await open(tester);
    expect(find.text('Tienes 2 novedades'), findsOneWidget);

    await tester.tap(find.text('Ver'));
    await tester.pumpAndSettle();
    final titles = tester
        .widgetList<ListTile>(
          find.descendant(
            of: find.byType(BottomSheet),
            matching: find.byType(ListTile),
          ),
        )
        .map((tile) => (tile.title! as Text).data);
    expect(titles, ['Playa', 'Cena']);
    expect(find.text('Vota la fecha'), findsOneWidget);

    await tester.tap(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('Playa'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Novedades'), findsNothing);
    expect(currentLocation(tester).path, '/events/event-3');
  });

  testWidgets('leaves out a closed vote and the event on screen, but marks '
      'them', (tester) async {
    notifications.unseen = [
      _news('n-1', kind: NotificationKind.pollOpened, pollClosed: true),
      _news('n-2', eventId: 'event-3', eventTitle: 'Playa'),
    ];
    // Starts there, as from an address: by the time the news arrives, the
    // router is on the event.
    tester.binding.platformDispatcher.defaultRouteNameTestValue =
        '/events/event-3';
    addTearDown(
      tester.binding.platformDispatcher.clearDefaultRouteNameTestValue,
    );
    await tester.pumpWidget(
      appWith(
        auth,
        events: FakeEventsRepository()
          ..events = [testEvent(id: 'event-3', title: 'Playa')],
        push: push,
        notifications: notifications,
        overrides: [clockProvider.overrideWithValue(() => _now)],
      ),
    );
    await tester.pumpAndSettle();
    expect(currentLocation(tester).path, '/events/event-3');

    expect(find.byType(SnackBar), findsNothing);
    expect(notifications.marked, contains('seen n-1,n-2'));
  });

  group('a repetition', () {
    setUp(() {
      events
        ..repeatCodes['event-9'] = 'code-9'
        ..invites['code-9'] = testEvent(id: 'event-9', organizerId: 'user-2');
    });

    UnseenNotification repeated(String id) =>
        _news(id, kind: NotificationKind.eventRepeated, repeatId: 'event-9');

    testWidgets('is told also in the screen of the old event, and opens the '
        'invitation', (tester) async {
      notifications.unseen = [repeated('n-1')];
      await open(tester, '/events/event-2');

      expect(find.text('Cena: Se repite. ¿Te apuntas?'), findsOneWidget);
      await tester.tap(find.text('Ver'));
      await tester.pumpAndSettle();
      expect(currentLocation(tester).toString(), '/invite?code=code-9');
    });

    testWidgets('opens the invitation from the list', (tester) async {
      notifications.unseen = [repeated('n-1'), _news('n-2')];
      await open(tester);
      await tester.tap(find.text('Ver'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.event_repeat), findsOneWidget);

      await tester.tap(find.text('Se repite. ¿Te apuntas?'));
      await tester.pumpAndSettle();
      expect(currentLocation(tester).toString(), '/invite?code=code-9');
    });
  });

  testWidgets('leaves out the reminder of an event that has started', (
    tester,
  ) async {
    notifications.unseen = [
      _news('n-1', kind: NotificationKind.eventReminder, eventStartsAt: _now),
      _news('n-2', kind: NotificationKind.eventCancelled),
    ];
    await open(tester);

    expect(find.text('Cena: Se ha cancelado'), findsOneWidget);
    expect(notifications.marked, ['seen n-1,n-2']);
  });

  testWidgets('only the last week', (tester) async {
    notifications.unseen = [_news('n-1', age: const Duration(days: 8))];
    await open(tester);

    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('checks again when the app comes back', (tester) async {
    await open(tester);
    expect(find.byType(SnackBar), findsNothing);

    notifications.unseen = [_news('n-1')];
    await comeBack(tester);
    expect(find.text('Cena: Luis se ha unido'), findsOneWidget);
  });

  testWidgets('after signing in', (tester) async {
    auth = FakeAuthRepository();
    notifications.unseen = [_news('n-1')];
    await open(tester);
    expect(find.byType(SnackBar), findsNothing);

    auth.emit(testUser);
    await tester.pumpAndSettle();
    expect(find.text('Cena: Luis se ha unido'), findsOneWidget);
  });

  testWidgets('not where push works', (tester) async {
    push.isSupported = true;
    notifications.unseen = [_news('n-1')];
    await open(tester);

    expect(find.byType(SnackBar), findsNothing);
    expect(notifications.marked, isEmpty);
  });

  testWidgets('a failure says nothing', (tester) async {
    notifications.failure = NotificationsFailure.network;
    await open(tester);

    expect(find.byType(SnackBar), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
