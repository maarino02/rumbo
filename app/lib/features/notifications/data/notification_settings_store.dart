import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

final notificationSettingsStoreProvider = Provider<NotificationSettingsStore>(
  (ref) => NotificationSettingsStore(SharedPreferencesAsync()),
);

/// What this device remembers about notifications between one run of the app
/// and the next. Nothing here is secret.
class NotificationSettingsStore {
  NotificationSettingsStore(this._preferences);

  final SharedPreferencesAsync _preferences;

  static const _installationIdKey = 'notifications.installation_id';

  // One per account: each person who uses the device decides for themselves.
  static String _wantedKey(String userId) => 'notifications.wanted.$userId';

  /// Whether the user wants notifications on this device, or `null` if they
  /// have not been asked.
  Future<bool?> wanted(String userId) =>
      _preferences.getBool(_wantedKey(userId));

  Future<void> setWanted(String userId, {required bool wanted}) =>
      _preferences.setBool(_wantedKey(userId), wanted);

  /// The id this device was registered with, or `null` if it is not
  /// registered. Needed to delete this device and not the others of the user.
  Future<String?> installationId() =>
      _preferences.getString(_installationIdKey);

  Future<void> setInstallationId(String? id) => id == null
      ? _preferences.remove(_installationIdKey)
      : _preferences.setString(_installationIdKey, id);
}
