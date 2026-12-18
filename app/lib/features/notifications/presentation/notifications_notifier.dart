import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rumbo/features/auth/presentation/auth_state_provider.dart';
import 'package:rumbo/features/notifications/data/notification_settings_store.dart';
import 'package:rumbo/features/notifications/data/push_devices_repository.dart';
import 'package:rumbo/features/notifications/data/push_messaging.dart';
import 'package:rumbo/features/notifications/domain/notifications_failure.dart';
import 'package:rumbo/features/notifications/domain/notifications_status.dart';

/// Whether the signed-in user receives notifications on this device.
///
/// The whole app listens to it (see `RumboApp`), so it runs at startup and on
/// every sign-in, and not only when a screen shows it.
final notificationsProvider =
    AsyncNotifierProvider<NotificationsNotifier, NotificationsStatus>(
      NotificationsNotifier.new,
    );

class NotificationsNotifier extends AsyncNotifier<NotificationsStatus> {
  /// How long signing out waits for the device to be deleted.
  static const signOutTimeout = Duration(seconds: 5);

  /// The end of the last change to the registration of this device. See
  /// [_inOrder].
  Future<void> _lastChange = Future.value();

  PushMessaging get _messaging => ref.read(pushMessagingProvider);
  PushDevicesRepository get _devices => ref.read(pushDevicesRepositoryProvider);
  NotificationSettingsStore get _store =>
      ref.read(notificationSettingsStoreProvider);
  String? get _userId => ref.read(currentUserProvider)?.id;

  /// Runs again when another user signs in, or nobody is left.
  @override
  Future<NotificationsStatus> build() async {
    final userId = ref.watch(currentUserProvider.select((user) => user?.id));
    if (!_messaging.isSupported) return NotificationsStatus.unsupported;

    final wanted = userId == null ? false : await _store.wanted(userId);
    if (userId == null || wanted != true) {
      // Nobody here wants them, but the device may still be registered: the
      // session expired, or signing out could not reach the server.
      _inOrder(_unregisterLeftover).ignore();
      return wanted == null
          ? NotificationsStatus.notAsked
          : NotificationsStatus.off;
    }

    try {
      if (!await _messaging.hasPermission()) return NotificationsStatus.blocked;
    } on NotificationsFailure {
      // Firebase could not start. What the user chose still holds, and the
      // next start tries again.
      return NotificationsStatus.on;
    }
    // On every start: the id can change, and the server deletes the devices
    // that Firebase reports as gone. Nobody waits for it, and if it fails the
    // next start tries again.
    _inOrder(() => _register(userId)).ignore();
    return NotificationsStatus.on;
  }

  /// Turns notifications on, asking for permission if needed, and returns how
  /// they end: [NotificationsStatus.blocked] without it. Throws a
  /// [NotificationsFailure] if the device could not be registered.
  Future<NotificationsStatus> enable() async {
    final userId = _userId;
    if (userId == null) return NotificationsStatus.off;
    // Outside the queue: browsers only ask right after a tap.
    final granted = await _messaging.requestPermission();
    if (granted) await _inOrder(() => _register(userId));
    await _store.setWanted(userId, wanted: true);
    final status = granted
        ? NotificationsStatus.on
        : NotificationsStatus.blocked;
    _show(userId, status);
    return status;
  }

  /// Turns notifications off on this device; the others of the user keep
  /// theirs. Throws a [NotificationsFailure] if it could not.
  Future<void> disable() async {
    final userId = _userId;
    if (userId == null) return;
    await _inOrder(_unregister);
    await _store.setWanted(userId, wanted: false);
    _show(userId, NotificationsStatus.off);
  }

  /// Remembers that the user said no when asked, so they are not asked again.
  Future<void> decline() async {
    final userId = _userId;
    if (userId == null) return;
    await _store.setWanted(userId, wanted: false);
    _show(userId, NotificationsStatus.off);
  }

  /// Unregisters the device before the user signs out: afterwards they could
  /// not delete it. What they chose is kept for when they come back.
  ///
  /// It never fails nor takes long, because it must not keep anybody from
  /// signing out. If it could not, [build] tries again without a session.
  Future<void> unregisterToSignOut() async {
    try {
      await _inOrder(_unregister).timeout(signOutTimeout);
    } on Exception {
      // See above.
    }
  }

  Future<void> _register(String userId) async {
    if (_userId != userId) return;
    final id = await _messaging.register();
    // Before telling the server: if that fails, the device can still be
    // unregistered later.
    await _store.setInstallationId(id);
    // The server gives the device to whoever is signed in now.
    if (_userId != userId) return;
    await _devices.register(id);
  }

  /// Either of the two is enough to stop the notifications: without the row
  /// the server sends nothing, and without the registration Firebase rejects
  /// it, and then the server deletes the row.
  Future<void> _unregister() async {
    final id = await _store.installationId();
    if (id == null) return;
    final done = await Future.wait([
      _succeeds(_devices.delete(id)),
      _succeeds(_messaging.unregister()),
    ]);
    if (!done.contains(true)) throw NotificationsFailure.network;
    await _store.setInstallationId(null);
  }

  Future<void> _unregisterLeftover() async {
    if (await _store.installationId() == null) return;
    await _messaging.unregister();
    await _store.setInstallationId(null);
  }

  static Future<bool> _succeeds(Future<void> action) async {
    try {
      await action;
      return true;
    } on NotificationsFailure {
      return false;
    }
  }

  /// Runs [change] once the previous ones have finished, whether they failed
  /// or not. Otherwise, the registration of the start could end after the user
  /// turned notifications off, and turn them on again.
  Future<void> _inOrder(Future<void> Function() change) {
    final result = _lastChange.then((_) => change());
    _lastChange = result.catchError((_) {});
    return result;
  }

  /// Shows [status], unless another user signed in meanwhile.
  void _show(String userId, NotificationsStatus status) {
    if (ref.mounted && _userId == userId) state = AsyncData(status);
  }
}
