import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rumbo/core/config/app_config.dart';

/// Where the web app is served ([AppConfig.webUrl]), as a provider so tests
/// can replace it: `flutter test` compiles no configuration.
final webUrlProvider = Provider<String>((ref) => AppConfig.webUrl);
