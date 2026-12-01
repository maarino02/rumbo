import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/app/app.dart';

void main() {
  // On the web, use clean URLs (/event/abc) instead of the default hash URLs
  // (/#/event/abc). It does nothing on Android and iOS.
  usePathUrlStrategy();
  // ProviderScope stores the state of every Riverpod provider in the app.
  runApp(const ProviderScope(child: RumboApp()));
}
