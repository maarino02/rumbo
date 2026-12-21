import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/app/app.dart';
import 'package:rumbo/app/retry.dart';
import 'package:rumbo/core/config/app_config.dart';
import 'package:rumbo/features/auth/data/auth_callback_uri.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Future<void> main() async {
  // On the web, use clean URLs (/event/abc) instead of the default hash URLs
  // (/#/event/abc). It does nothing on Android and iOS.
  usePathUrlStrategy();
  // Supabase uses plugins (for example, to store the session on the device)
  // before runApp, and plugins need the Flutter engine to be ready.
  WidgetsFlutterBinding.ensureInitialized();
  AppConfig.validate();
  // Restores the saved session, if any, before the first screen is shown.
  await Supabase.initialize(
    url: AppConfig.supabaseUrl,
    publishableKey: AppConfig.supabasePublishableKey,
    // Only links to /auth-callback are exchanged for a session: invitation
    // links also carry a `code`.
    authOptions: const FlutterAuthClientOptions(
      detectSessionInUriPredicate: isAuthCallbackUri,
    ),
  );
  // ProviderScope stores the state of every Riverpod provider in the app.
  runApp(const ProviderScope(retry: retryNetworkFailures, child: RumboApp()));
}
