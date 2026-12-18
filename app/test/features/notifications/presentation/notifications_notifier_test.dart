import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/features/auth/data/auth_repository.dart';
import 'package:rumbo/features/auth/domain/auth_user.dart';
import 'package:rumbo/features/notifications/data/notification_settings_store.dart';
import 'package:rumbo/features/notifications/data/push_devices_repository.dart';
import 'package:rumbo/features/notifications/data/push_messaging.dart';
import 'package:rumbo/features/notifications/domain/notifications_failure.dart';
import 'package:rumbo/features/notifications/domain/notifications_status.dart';
import 'package:rumbo/features/notifications/presentation/notifications_notifier.dart';

import '../../../helpers/fake_auth_repository.dart';
import '../../../helpers/fake_notifications.dart';

const _otherUser = AuthUser(id: 'user-2', email: 'luis@example.com');

void main() {
  late List<String> log;
  late FakeAuthRepository auth;
  late FakePushMessaging messaging;
  late FakePushDevicesRepository devices;
  late FakeNotificationSettingsStore store;
  late ProviderContainer container;

  setUp(() {
    log = [];
    auth = FakeAuthRepository(user: testUser);
    messaging = FakePushMessaging(isSupported: true, log: log);
    devices = FakePushDevicesRepository(log: log);
    store = FakeNotificationSettingsStore();
  });

  NotificationsNotifier notifier() =>
      container.read(notificationsProvider.notifier);
  NotificationsStatus? status() => container.read(notificationsProvider).value;

  /// Lets everything that waits for nothing else finish.
  Future<void> settle() => pumpEventQueue();

  /// Starts the app, as `RumboApp` does: listening to the provider.
  Future<void> start() async {
    container = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        authRepositoryProvider.overrideWithValue(auth),
        pushMessagingProvider.overrideWithValue(messaging),
        pushDevicesRepositoryProvider.overrideWithValue(devices),
        notificationSettingsStoreProvider.overrideWithValue(store),
      ],
    );
    addTearDown(auth.close);
    addTearDown(container.dispose);
    container.listen(notificationsProvider, (_, _) {});
    await settle();
  }

  /// The device as it is after the user turned notifications on.
  void alreadyOn() {
    store
      ..choices[testUser.id] = true
      ..id = 'fid-1';
    messaging.permission = true;
  }

  group('at startup', () {
    test('a device without push is unsupported', () async {
      messaging.isSupported = false;
      await start();

      expect(status(), NotificationsStatus.unsupported);
      expect(log, isEmpty);
    });

    test('a user who was not asked yet contacts nobody', () async {
      await start();

      expect(status(), NotificationsStatus.notAsked);
      expect(log, isEmpty);
    });

    test('registers the device again if they are on', () async {
      alreadyOn();
      await start();

      expect(status(), NotificationsStatus.on);
      expect(log, ['fcm register', 'save fid-1']);
    });

    test('stays on if registering again fails', () async {
      alreadyOn();
      devices.failure = NotificationsFailure.network;
      await start();

      expect(status(), NotificationsStatus.on);
    });

    test('stays on if Firebase cannot start', () async {
      alreadyOn();
      messaging.failure = NotificationsFailure.unknown;
      await start();

      expect(status(), NotificationsStatus.on);
    });

    test('is blocked if the permission was taken away', () async {
      alreadyOn();
      messaging.permission = false;
      await start();

      expect(status(), NotificationsStatus.blocked);
      expect(log, isEmpty);
    });

    test('without a session, unregisters a device left behind', () async {
      auth = FakeAuthRepository();
      store.id = 'fid-1';
      await start();

      expect(log, ['fcm unregister']);
      expect(store.id, isNull);
    });

    test('tries again next time if it could not unregister it', () async {
      auth = FakeAuthRepository();
      store.id = 'fid-1';
      messaging.failure = NotificationsFailure.network;
      await start();

      expect(store.id, 'fid-1');
    });
  });

  group('enable', () {
    test('asks for permission, registers and remembers it', () async {
      await start();
      await notifier().enable();

      expect(log, ['ask', 'fcm register', 'save fid-1']);
      expect(status(), NotificationsStatus.on);
      expect(store.choices, {testUser.id: true});
      expect(store.id, 'fid-1');
    });

    test('is blocked without permission, and registers nothing', () async {
      messaging.answer = false;
      await start();
      await notifier().enable();

      expect(log, ['ask']);
      expect(status(), NotificationsStatus.blocked);
      // Once allowed in the settings, the next start registers the device.
      expect(store.choices, {testUser.id: true});
    });

    test('fails and stays as it was if the server cannot be reached', () async {
      devices.failure = NotificationsFailure.network;
      await start();

      await expectLater(
        notifier().enable(),
        throwsA(NotificationsFailure.network),
      );
      expect(status(), NotificationsStatus.notAsked);
      expect(store.choices, isEmpty);
      // Firebase did register it: kept, to unregister it later.
      expect(store.id, 'fid-1');
    });
  });

  test('decline remembers the answer and contacts nobody', () async {
    await start();
    await notifier().decline();

    expect(status(), NotificationsStatus.off);
    expect(store.choices, {testUser.id: false});
    expect(log, isEmpty);
  });

  group('disable', () {
    Future<void> startOn() async {
      alreadyOn();
      await start();
      log.clear();
    }

    test('deletes the device and remembers it', () async {
      await startOn();
      await notifier().disable();

      expect(log, ['delete fid-1', 'fcm unregister']);
      expect(status(), NotificationsStatus.off);
      expect(store.choices, {testUser.id: false});
      expect(store.id, isNull);
    });

    test('is enough with the server', () async {
      await startOn();
      messaging.failure = NotificationsFailure.unknown;
      await notifier().disable();

      expect(status(), NotificationsStatus.off);
    });

    test('is enough with Firebase', () async {
      await startOn();
      devices.failure = NotificationsFailure.network;
      await notifier().disable();

      expect(status(), NotificationsStatus.off);
    });

    test('fails and stays on if neither can be reached', () async {
      await startOn();
      messaging.failure = NotificationsFailure.network;
      devices.failure = NotificationsFailure.network;

      await expectLater(
        notifier().disable(),
        throwsA(NotificationsFailure.network),
      );
      expect(status(), NotificationsStatus.on);
      expect(store.choices, {testUser.id: true});
      expect(store.id, 'fid-1');
    });

    test('waits for the registration of the start', () async {
      alreadyOn();
      messaging.registerPending = Completer();
      await start();
      final disabling = notifier().disable();
      await settle();
      expect(log, ['fcm register']);

      messaging.registerPending!.complete();
      await disabling;

      expect(log, [
        'fcm register',
        'save fid-1',
        'delete fid-1',
        'fcm unregister',
      ]);
    });
  });

  group('signing out', () {
    test('deletes the device and keeps the choice', () async {
      alreadyOn();
      await start();
      log.clear();
      await notifier().unregisterToSignOut();
      auth.emit(null);
      await settle();

      expect(log, ['delete fid-1', 'fcm unregister']);
      expect(store.choices, {testUser.id: true});

      log.clear();
      auth.emit(testUser);
      await settle();
      expect(status(), NotificationsStatus.on);
      expect(log, ['fcm register', 'save fid-1']);
    });

    test('never fails', () async {
      alreadyOn();
      await start();
      messaging.failure = NotificationsFailure.network;
      devices.failure = NotificationsFailure.network;

      await expectLater(notifier().unregisterToSignOut(), completes);
      expect(store.id, 'fid-1');
    });

    // testWidgets for its clock, which only moves with pump(duration).
    testWidgets('does not wait longer than its limit', (tester) async {
      alreadyOn();
      messaging.unregisterPending = Completer();
      unawaited(start());
      await tester.pump();
      var finished = false;
      unawaited(notifier().unregisterToSignOut().then((_) => finished = true));

      await tester.pump(
        NotificationsNotifier.signOutTimeout - const Duration(seconds: 1),
      );
      expect(finished, isFalse);
      await tester.pump(const Duration(seconds: 1));
      expect(finished, isTrue);
    });
  });

  test('another account does not inherit the notifications', () async {
    alreadyOn();
    await start();
    log.clear();
    auth.emit(_otherUser);
    await settle();

    expect(status(), NotificationsStatus.notAsked);
    expect(log, ['fcm unregister']);
    expect(store.id, isNull);
  });

  test('a registration in progress is not given to another account', () async {
    alreadyOn();
    messaging.registerPending = Completer();
    await start();
    auth.emit(_otherUser);
    await settle();
    messaging.registerPending!.complete();
    await settle();

    expect(log, ['fcm register', 'fcm unregister']);
  });
}
