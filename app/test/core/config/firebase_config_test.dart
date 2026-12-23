import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/core/config/firebase_config.dart';

void main() {
  // Tests run from the app/ folder.
  final worker = File('web/${FirebaseConfig.webServiceWorkerPath}');

  /// The value of `key: 'value'` in the service worker.
  String? workerValue(String key) =>
      RegExp("$key: '([^']*)'").firstMatch(worker.readAsStringSync())?.group(1);

  test('the service worker has the same configuration as the app', () {
    const web = FirebaseConfig.web;
    expect(workerValue('apiKey'), web.apiKey);
    expect(workerValue('projectId'), web.projectId);
    expect(workerValue('messagingSenderId'), web.messagingSenderId);
    expect(workerValue('appId'), web.appId);
  });

  test('the service worker loads the version of the SDK that the app uses', () {
    final versions = RegExp(r'firebasejs/([\d.]+)/')
        .allMatches(worker.readAsStringSync())
        .map((match) => match.group(1));
    expect(versions, hasLength(2));
    expect(versions.toSet(), {_pluginSdkVersion()});
  });

  test('the service worker answers a tap before Firebase does', () {
    final source = worker.readAsStringSync();
    // The listeners run in the order they were added, and Firebase adds its
    // own when it loads.
    final own = source.indexOf("addEventListener('notificationclick'");
    expect(own, isNonNegative);
    expect(own, lessThan(source.indexOf('importScripts(')));
  });

  test('the service worker and the app agree on their message', () {
    final app = File('lib/features/notifications/data/browser_push_web.dart')
        .readAsStringSync();
    final code = worker.readAsStringSync();
    expect(
      code,
      contains(
        '{ openEventId: eventId, openKind: kind, openRepeatId: repeatId }',
      ),
    );
    for (final key in ['openEventId', 'openKind', 'openRepeatId']) {
      expect(app, contains("text('$key')"), reason: key);
    }
    // The same kinds and addresses as the function that sends them, and as
    // PushMessage.route.
    expect(code, contains("kind === 'chat_message'"));
    expect(code, contains(r'`${event}/chat`'));
    expect(code, contains("kind === 'event_repeated'"));
    expect(code, contains(r'`${app}join/'));
  });

  test('Android uses the same project, with the id of the app', () {
    final services = jsonDecode(
      File('android/app/google-services.json').readAsStringSync(),
    ) as Map<String, Object?>;
    final project = services['project_info']! as Map<String, Object?>;
    expect(project['project_id'], FirebaseConfig.web.projectId);
    expect(project['project_number'], FirebaseConfig.web.messagingSenderId);
    expect(jsonEncode(services), contains('"io.github.maarino02.rumbo"'));
  });

  test('push is for Android, and not for iOS', () {
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    expect(FirebaseConfig.isSupported, isTrue);
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    expect(FirebaseConfig.isSupported, isFalse);
  });
}

/// The version of the Firebase JavaScript SDK that the Flutter plugin loads.
/// The plugin does not export it, so it is read from its installed source: after
/// an update of the plugin, the test asks for the same one in the service worker.
String? _pluginSdkVersion() {
  final config = File('.dart_tool/package_config.json');
  final packages =
      (jsonDecode(config.readAsStringSync())
              as Map<String, Object?>)['packages']!
          as List<Object?>;
  final plugin = packages.cast<Map<String, Object?>>().firstWhere(
    (package) => package['name'] == 'firebase_core_web',
  );
  // With a slash at the end, resolve() adds to the folder instead of replacing it.
  final root = config.absolute.uri.resolve('${plugin['rootUri']}/');
  final source = File.fromUri(
    root.resolve('lib/src/firebase_sdk_version.dart'),
  );
  return RegExp(r"supportedFirebaseJsSdkVersion = '([^']*)'")
      .firstMatch(source.readAsStringSync())
      ?.group(1);
}
