import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/app/app.dart';

void main() {
  // ProviderScope stores the state of every Riverpod provider in the app.
  runApp(const ProviderScope(child: RumboApp()));
}
