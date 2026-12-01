import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/app/router.dart';
import 'package:rumbo/app/theme.dart';

/// Root widget of the app.
///
/// Configures app-wide settings (title and theme) and hands navigation over
/// to the router.
class RumboApp extends ConsumerWidget {
  const RumboApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(routerProvider);
    return MaterialApp.router(
      title: 'Rumbo',
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      // Follow the light or dark mode of the device or browser.
      themeMode: ThemeMode.system,
      routerConfig: router,
    );
  }
}
