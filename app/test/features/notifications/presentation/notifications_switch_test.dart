import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/features/notifications/data/app_settings.dart';
import 'package:rumbo/features/notifications/domain/notifications_failure.dart';
import 'package:rumbo/features/notifications/presentation/notification_texts.dart';

import '../../../helpers/fake_auth_repository.dart';
import '../../../helpers/fake_notifications.dart';

final _switch = find.byType(SwitchListTile);

void main() {
  late FakeAuthRepository auth;
  late FakePushMessaging push;
  late FakePushDevicesRepository devices;
  late FakeNotificationSettingsStore settings;
  late int settingsOpened;

  setUp(() {
    auth = FakeAuthRepository(user: testUser);
    push = FakePushMessaging(isSupported: true);
    devices = FakePushDevicesRepository();
    settings = FakeNotificationSettingsStore();
    settingsOpened = 0;
  });
  tearDown(() => auth.close());

  /// [web] removes the button to the settings, as in a browser.
  Future<void> open(WidgetTester tester, {bool web = false}) => pumpAppAt(
    tester,
    auth,
    push: push,
    pushDevices: devices,
    notificationSettings: settings,
    location: '/profile',
    overrides: [
      openAppSettingsProvider.overrideWithValue(
        web ? null : () async => settingsOpened++,
      ),
    ],
  );

  void alreadyOn() {
    settings
      ..choices[testUser.id] = true
      ..id = 'fid-1';
    push.permission = true;
  }

  bool isOn(WidgetTester tester) =>
      tester.widget<SwitchListTile>(_switch).value;

  Future<void> tap(WidgetTester tester) async {
    await tester.ensureVisible(_switch);
    await tester.tap(_switch);
    await tester.pumpAndSettle();
  }

  testWidgets('is hidden where there are no notifications', (tester) async {
    push.isSupported = false;
    await open(tester);

    expect(_switch, findsNothing);
  });

  testWidgets('turns them on and off', (tester) async {
    await open(tester);
    expect(isOn(tester), isFalse);

    await tap(tester);
    expect(isOn(tester), isTrue);
    expect(settings.id, 'fid-1');
    expect(find.text('Abrir ajustes'), findsNothing);

    await tap(tester);
    expect(isOn(tester), isFalse);
    expect(settings.id, isNull);
  });

  testWidgets('cannot be tapped again while it changes', (tester) async {
    push.registerPending = Completer();
    await open(tester);
    await tap(tester);

    expect(isOn(tester), isTrue);
    expect(tester.widget<SwitchListTile>(_switch).onChanged, isNull);
    push.registerPending!.complete();
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(_switch).onChanged, isNotNull);
  });

  testWidgets('goes back and says why if it fails', (tester) async {
    devices.failure = NotificationsFailure.network;
    await open(tester);
    await tap(tester);

    expect(isOn(tester), isFalse);
    expect(
      find.text(
        notificationsFailureMessage(
          NotificationsFailure.network,
          enabling: true,
        ),
      ),
      findsOneWidget,
    );
  });

  testWidgets('without permission it explains it and opens the settings', (
    tester,
  ) async {
    push.answer = false;
    await open(tester);
    await tap(tester);

    expect(isOn(tester), isFalse);
    expect(
      find.text(notificationsBlockedMessage(canOpenSettings: true)),
      findsOneWidget,
    );
    await tester.ensureVisible(find.text('Abrir ajustes'));
    await tester.tap(find.text('Abrir ajustes'));
    expect(settingsOpened, 1);
  });

  testWidgets('turns on when the user comes back with permission', (
    tester,
  ) async {
    alreadyOn();
    push.permission = false;
    await open(tester);
    expect(isOn(tester), isFalse);

    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    push.permission = true;
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pumpAndSettle();

    expect(isOn(tester), isTrue);
  });

  testWidgets('a browser cannot open its settings', (tester) async {
    alreadyOn();
    push.permission = false;
    await open(tester, web: true);

    expect(
      find.text(notificationsBlockedMessage(canOpenSettings: false)),
      findsOneWidget,
    );
    expect(find.text('Abrir ajustes'), findsNothing);
  });
}
