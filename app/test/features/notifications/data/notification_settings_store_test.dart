import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:rumbo/features/notifications/data/notification_settings_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MockPreferences extends Mock implements SharedPreferencesAsync {}

void main() {
  late Map<String, Object> saved;
  late NotificationSettingsStore store;

  setUp(() {
    saved = {};
    final preferences = _MockPreferences();
    when(() => preferences.getBool(any())).thenAnswer(
      (call) async => saved[call.positionalArguments.first] as bool?,
    );
    when(() => preferences.getString(any())).thenAnswer(
      (call) async => saved[call.positionalArguments.first] as String?,
    );
    when(() => preferences.setBool(any(), any())).thenAnswer((call) async {
      final [key as String, value as bool] = call.positionalArguments;
      saved[key] = value;
    });
    when(() => preferences.setString(any(), any())).thenAnswer((call) async {
      final [key as String, value as String] = call.positionalArguments;
      saved[key] = value;
    });
    when(
      () => preferences.remove(any()),
    ).thenAnswer((call) async => saved.remove(call.positionalArguments.first));
    store = NotificationSettingsStore(preferences);
  });

  test('keeps the choice of each account apart', () async {
    await store.setWanted('user-1', wanted: true);
    await store.setWanted('user-2', wanted: false);

    expect(await store.wanted('user-1'), isTrue);
    expect(await store.wanted('user-2'), isFalse);
    expect(await store.wanted('user-3'), isNull);
  });

  test('saves and forgets the installation id', () async {
    expect(await store.installationId(), isNull);
    await store.setInstallationId('fid-1');
    expect(await store.installationId(), 'fid-1');
    await store.setInstallationId(null);
    expect(await store.installationId(), isNull);
  });
}
