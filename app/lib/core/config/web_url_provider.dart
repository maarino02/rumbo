import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rumbo/core/config/app_config.dart';

/// Where the web app is served ([AppConfig.webUrl]), as a provider so tests
/// can replace it: `flutter test` compiles no configuration.
final webUrlProvider = Provider<String>((ref) => AppConfig.webUrl);

/// The page that explains what Rumbo is, or `null` outside the web: whoever
/// has installed the app already knows, but a visitor of the web only finds
/// the sign-in screen.
final aboutUrlProvider = Provider<Uri?>(
  (ref) => kIsWeb ? Uri.parse('${ref.watch(webUrlProvider)}/about/') : null,
);
