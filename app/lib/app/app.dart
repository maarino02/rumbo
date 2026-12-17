import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/app/router.dart';
import 'package:rumbo/app/sharing_banner.dart';
import 'package:rumbo/app/theme.dart';
import 'package:rumbo/features/notifications/presentation/notifications_notifier.dart';

/// Root widget of the app.
///
/// Configures app-wide settings (title, theme and language) and hands
/// navigation over to the router.
class RumboApp extends ConsumerWidget {
  const RumboApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(routerProvider);
    // Providers only run while something listens to them. Nothing is drawn
    // here: this keeps the device registered from the start of the app.
    ref.listen(notificationsProvider, (_, _) {});
    return MaterialApp.router(
      title: 'Rumbo',
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      // Follow the light or dark mode of the device or browser.
      themeMode: ThemeMode.system,
      // Always Spanish, like every text of the app, whatever the language of
      // the device. The delegates (from material_ui, which replaces the ones
      // of flutter_localizations) translate the texts built into Material,
      // Cupertino and the widgets (dialog buttons, date pickers...) and load
      // the Spanish date formats that intl's DateFormat uses.
      locale: const Locale('es'),
      supportedLocales: const [Locale('es')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      routerConfig: router,
      // Around the navigator, so the strip stays above every screen.
      builder: (context, child) => SharingBanner(child: child!),
    );
  }
}
