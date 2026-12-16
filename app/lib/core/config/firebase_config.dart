import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

/// The Firebase project that delivers the push notifications, the same in
/// every environment.
///
/// These values are public by design: they identify the project but do not
/// allow sending anything. Only the key of a service account can, and it never
/// leaves the server.
abstract final class FirebaseConfig {
  /// Android has the same values in `android/app/google-services.json`.
  static const web = FirebaseOptions(
    apiKey: 'AIzaSyDUPiQRtUG3hytfCV0YDFy-Oy0aMZu8e8U',
    projectId: 'rumbo-quedadas',
    messagingSenderId: '339138674645',
    appId: '1:339138674645:web:dd2239c9e1c9195c0fc75c',
  );

  /// Public half of the key pair that signs web pushes: the browser only
  /// accepts the ones signed with the other half, which Firebase keeps.
  static const webVapidKey =
      'BDxmnhDMQ__YpOkjT7BqVnY_NRy-Z-yFx1ncSKnpGo_Xg1AJOYqg1yEPX9ktWvwR-'
      'qN25fQ6K1hQOZzc3xEWby8';

  /// Relative to the address of the app, which is not the root of the domain
  /// on GitHub Pages. The file explains why it has its own folder.
  static const webServiceWorkerPath = 'push/firebase-messaging-sw.js';

  /// iOS is left out: it has no push without a paid Apple account (ADR-0004).
  static bool get isSupported =>
      kIsWeb || defaultTargetPlatform == TargetPlatform.android;

  /// Connects the app to Firebase. Called when the user turns notifications
  /// on, not at startup, so no other device is registered with Google.
  static Future<void> initialize() async {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(options: kIsWeb ? web : null);
    }
  }
}
