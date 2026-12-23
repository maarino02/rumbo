import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/features/notifications/data/notification_settings_store.dart';
import 'package:rumbo/features/notifications/data/notifications_repository.dart';
import 'package:rumbo/features/notifications/data/push_devices_repository.dart';
import 'package:rumbo/features/notifications/data/push_messaging.dart';
import 'package:rumbo/features/notifications/domain/notifications_failure.dart';
import 'package:rumbo/features/notifications/domain/push_message.dart';
import 'package:rumbo/features/notifications/domain/unseen_notification.dart';

/// A [PushMessaging] without Firebase. By default the device does not support
/// push, so the tests of other features are not asked about notifications.
class FakePushMessaging extends Fake implements PushMessaging {
  FakePushMessaging({this.isSupported = false, this.log});

  @override
  bool isSupported;

  /// Where the calls are written, shared with [FakePushDevicesRepository] to
  /// check their order.
  final List<String>? log;

  /// Whether the app has permission, and what the user answers when asked.
  bool permission = false;
  bool answer = true;

  /// When set, every call fails with it.
  NotificationsFailure? failure;

  /// When set, registering or unregistering waits for it.
  Completer<void>? registerPending;
  Completer<void>? unregisterPending;

  @override
  Future<bool> hasPermission() async {
    if (failure case final failure?) throw failure;
    return permission;
  }

  @override
  Future<bool> requestPermission() async {
    log?.add('ask');
    if (failure case final failure?) throw failure;
    return permission = answer;
  }

  @override
  Future<String> register() async {
    log?.add('fcm register');
    await registerPending?.future;
    if (failure case final failure?) throw failure;
    return 'fid-1';
  }

  @override
  Future<void> unregister() async {
    log?.add('fcm unregister');
    await unregisterPending?.future;
    if (failure case final failure?) throw failure;
  }

  /// What arrives while the app is in front, and what the user taps. Broadcast
  /// to know whether somebody listens.
  final incoming = StreamController<PushMessage>.broadcast();
  final taps = StreamController<PushMessage>.broadcast();

  /// The notification that opened the app.
  PushMessage? initialMessage;

  @override
  Stream<PushMessage> received() => incoming.stream;

  @override
  Stream<PushMessage> opened() async* {
    if (initialMessage case final message?) {
      initialMessage = null;
      yield message;
    }
    yield* taps.stream;
  }
}

class FakePushDevicesRepository extends Fake implements PushDevicesRepository {
  FakePushDevicesRepository({this.log});

  final List<String>? log;

  /// When set, every call fails with it.
  NotificationsFailure? failure;

  @override
  Future<void> register(String installationId) async {
    log?.add('save $installationId');
    if (failure case final failure?) throw failure;
  }

  @override
  Future<void> delete(String installationId) async {
    log?.add('delete $installationId');
    if (failure case final failure?) throw failure;
  }
}

class FakeNotificationSettingsStore extends Fake
    implements NotificationSettingsStore {
  final choices = <String, bool>{};
  String? id;

  @override
  Future<bool?> wanted(String userId) async => choices[userId];

  @override
  Future<void> setWanted(String userId, {required bool wanted}) async =>
      choices[userId] = wanted;

  @override
  Future<String?> installationId() async => id;

  @override
  Future<void> setInstallationId(String? id) async => this.id = id;
}

class FakeNotificationsRepository extends Fake
    implements NotificationsRepository {
  /// What [fetchUnseen] returns.
  List<UnseenNotification> unseen = [];

  /// What was marked, in order: `seen n-1,n-2` and `event event-1`.
  final marked = <String>[];

  /// When set, every call fails with it.
  NotificationsFailure? failure;

  @override
  Future<List<UnseenNotification>> fetchUnseen({
    required DateTime since,
  }) async {
    if (failure case final failure?) throw failure;
    return unseen.where((n) => !n.createdAt.isBefore(since)).toList();
  }

  @override
  Future<void> markSeen(Iterable<String> ids) async {
    marked.add('seen ${ids.join(',')}');
    if (failure case final failure?) throw failure;
  }

  @override
  Future<void> markEventSeen(String eventId) async {
    marked.add('event $eventId');
    if (failure case final failure?) throw failure;
  }
}
