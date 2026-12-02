import 'package:flutter/foundation.dart';

/// Settings that change between environments: the local Supabase or the
/// hosted project.
///
/// The values are compiled into the app with
/// `--dart-define-from-file=config/<environment>.json`. They are public by
/// design: the data is protected by Row-Level Security, not by hiding the key.
abstract final class AppConfig {
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabasePublishableKey = String.fromEnvironment(
    'SUPABASE_PUBLISHABLE_KEY',
  );

  /// Where email links (sign-up confirmation, magic link) bring the user back
  /// to in the web app. It depends on where the app is served.
  static const authRedirectUrlWeb = String.fromEnvironment(
    'AUTH_REDIRECT_URL_WEB',
  );

  /// The same for Android and iOS: the custom scheme registered in
  /// `AndroidManifest.xml` and `Info.plist`, equal in every environment.
  static const authRedirectUrlMobile = 'rumbo://app/auth-callback';

  /// The redirect URL for the platform the app is running on.
  static String get authRedirectUrl =>
      kIsWeb ? authRedirectUrlWeb : authRedirectUrlMobile;

  /// Stops the app at startup if it was built without a valid configuration,
  /// instead of failing later with a confusing network error.
  ///
  /// The parameters default to the compiled values; tests pass their own.
  static void validate({
    String url = supabaseUrl,
    String publishableKey = supabasePublishableKey,
    String redirectUrlWeb = authRedirectUrlWeb,
  }) {
    if (url.isEmpty || publishableKey.isEmpty || redirectUrlWeb.isEmpty) {
      throw StateError(
        'Missing Supabase configuration. Run the app with '
        '--dart-define-from-file=config/local.json '
        '(or config/production.json).',
      );
    }
    // A secret key (sb_secret_...) bypasses Row-Level Security and must never
    // be shipped in the app.
    if (!publishableKey.startsWith('sb_publishable_')) {
      throw StateError(
        'SUPABASE_PUBLISHABLE_KEY must be a publishable key '
        '(sb_publishable_...).',
      );
    }
  }
}
