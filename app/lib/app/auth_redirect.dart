import 'package:rumbo/app/routes.dart';

/// Where to send the user before showing [location], or `null` to show it.
///
/// - Signed out, on a private route: to the sign-in screen, remembering the
///   original location in `from` (for example, an invitation link).
/// - Signed in, on the sign-in or sign-up screen: back to `from`, or home.
/// - On an open route: never redirected.
///
/// A plain function, without Flutter or Supabase, so it can be unit tested.
String? authRedirect({required bool signedIn, required Uri location}) {
  if (AppRoutes.open.contains(_withoutTrailingSlash(location.path))) {
    return null;
  }
  final onPublicRoute = AppRoutes.public.contains(location.path);

  if (!signedIn) {
    if (onPublicRoute) return null;
    // Home is where sign-in leads anyway: no need for `from`.
    final from = location.toString() == AppRoutes.home
        ? null
        : location.toString();
    return AppRoutes.withFrom(AppRoutes.login, from);
  }

  if (onPublicRoute) {
    return _internalPath(location.queryParameters['from']) ?? AppRoutes.home;
  }
  return null;
}

/// `/invite/` is the same route as `/invite`.
String _withoutTrailingSlash(String path) =>
    path.length > 1 && path.endsWith('/')
    ? path.substring(0, path.length - 1)
    : path;

/// Returns [from] only if it is a path inside the app.
///
/// `from` comes from the URL, so anyone can write it. Accepting
/// `https://evil.example` or `//evil.example` (a URL without scheme) would let
/// a crafted link send the user elsewhere after signing in: an open redirect.
String? _internalPath(String? from) {
  if (from == null || !from.startsWith('/')) return null;
  final uri = Uri.tryParse(from);
  if (uri == null || uri.hasScheme || uri.hasAuthority) return null;
  // Going back to a sign-in screen would only add an extra redirect.
  if (AppRoutes.public.contains(uri.path)) return null;
  return from;
}
