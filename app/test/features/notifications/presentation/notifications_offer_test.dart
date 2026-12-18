import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/features/notifications/domain/notifications_failure.dart';
import 'package:rumbo/features/notifications/presentation/notification_texts.dart';

import '../../../helpers/fake_auth_repository.dart';
import '../../../helpers/fake_events_repository.dart';
import '../../../helpers/fake_notifications.dart';

final _sheet = find.text('¿Te avisamos?');

void main() {
  late List<String> log;
  late FakeAuthRepository auth;
  late FakeEventsRepository events;
  late FakePushMessaging push;
  late FakeNotificationSettingsStore settings;

  setUp(() {
    log = [];
    auth = FakeAuthRepository(user: testUser);
    events = FakeEventsRepository();
    events.invites['abc'] = testEvent(id: 'event-2', organizerId: 'user-2');
    push = FakePushMessaging(isSupported: true, log: log);
    settings = FakeNotificationSettingsStore();
  });
  tearDown(() => auth.close());

  Future<void> open(WidgetTester tester, String location) => pumpAppAt(
    tester,
    auth,
    events: events,
    push: push,
    pushDevices: FakePushDevicesRepository(log: log),
    notificationSettings: settings,
    location: location,
  );

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text));
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  Future<void> join(WidgetTester tester) async {
    await open(tester, '/invite?code=abc');
    await tap(tester, 'Unirme');
  }

  testWidgets('after joining, yes asks for permission and opens the event', (
    tester,
  ) async {
    await join(tester);
    expect(_sheet, findsOneWidget);
    expect(events.joined, ['abc'], reason: 'the answer changes nothing');
    expect(log, isEmpty, reason: 'it explains before asking');

    await tap(tester, 'Activar avisos');

    expect(log, ['ask', 'fcm register', 'save fid-1']);
    expect(currentLocation(tester).path, '/events/event-2');
    expect(find.text('Te has unido a la quedada'), findsOneWidget);
  });

  testWidgets('no opens the event and asks for nothing', (tester) async {
    await join(tester);
    await tap(tester, 'Ahora no');

    expect(log, isEmpty);
    expect(settings.choices, {testUser.id: false});
    expect(currentLocation(tester).path, '/events/event-2');
  });

  testWidgets('closing it without answering is a no', (tester) async {
    await join(tester);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    expect(_sheet, findsNothing);
    expect(settings.choices, {testUser.id: false});
    expect(currentLocation(tester).path, '/events/event-2');
  });

  testWidgets('it is only offered once', (tester) async {
    settings.choices[testUser.id] = false;
    await join(tester);

    expect(_sheet, findsNothing);
    expect(currentLocation(tester).path, '/events/event-2');
  });

  testWidgets('a member who opens the event again is not asked', (
    tester,
  ) async {
    events.events = [events.invites['abc']!];
    await open(tester, '/invite?code=abc');
    await tap(tester, 'Ver quedada');

    expect(_sheet, findsNothing);
    expect(currentLocation(tester).path, '/events/event-2');
  });

  testWidgets('it is offered after creating an event', (tester) async {
    await open(tester, '/events/new');
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Título'),
      'Cena',
    );
    await tap(tester, 'Fecha por decidir');
    await tap(tester, 'Crear quedada');
    expect(_sheet, findsOneWidget);

    await tap(tester, 'Activar avisos');
    expect(log, ['ask', 'fcm register', 'save fid-1']);
    expect(currentLocation(tester).path, '/events/event-1');
  });

  for (final (name, prepare, message) in [
    (
      'the user denies the permission',
      () => push.answer = false,
      'Sin avisos. Puedes activarlos cuando quieras en tu perfil.',
    ),
    (
      'it fails',
      () => push.failure = NotificationsFailure.network,
      notificationsFailureMessage(NotificationsFailure.network, enabling: true),
    ),
  ]) {
    testWidgets('says so in the event if $name', (tester) async {
      prepare();
      await join(tester);
      await tap(tester, 'Activar avisos');
      // After the message about joining.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      expect(currentLocation(tester).path, '/events/event-2');
      expect(find.text(message), findsOneWidget);
    });
  }
}
