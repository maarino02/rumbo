import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:rumbo/core/presentation/not_found_screen.dart';
import 'package:rumbo/features/home/presentation/home_screen.dart';

/// Navigation of the app: maps each URL path to a screen.
///
/// It is a provider rather than a global variable so that it can read other
/// providers (for example the session, to redirect to sign-in) and so that
/// every test gets a fresh router from its own ProviderScope.
final routerProvider = Provider<GoRouter>((ref) {
  final router = GoRouter(
    routes: [
      GoRoute(path: '/', builder: (context, state) => const HomeScreen()),
    ],
    errorBuilder: (context, state) => const NotFoundScreen(),
  );
  ref.onDispose(router.dispose);
  return router;
});
