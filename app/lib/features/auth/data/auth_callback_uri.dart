import 'package:rumbo/app/routes.dart';

/// Parameters that Supabase adds to the links in its emails: a `code` to
/// exchange for a session (PKCE), or the reason the link failed.
const _authParameters = {
  'access_token',
  'code',
  'error',
  'error_code',
  'error_description',
};

/// Whether [uri] brings the user back from a Supabase email, so that
/// Supabase should exchange it for a session.
///
/// Supabase's default only looks at the parameters, and invitation links
/// also carry a `code` (`/invite/?code=...`): it would try to exchange the
/// invitation code for a session. Here the path must be
/// [AppRoutes.authCallback] as well. It matches both
/// `https://.../rumbo/auth-callback?code=...` (the web, under its base path)
/// and `rumbo://app/auth-callback?code=...` (mobile, where `app` is the host).
bool isAuthCallbackUri(Uri uri) {
  final path = uri.path.endsWith('/')
      ? uri.path.substring(0, uri.path.length - 1)
      : uri.path;
  if (!path.endsWith(AppRoutes.authCallback)) return false;

  // Some errors arrive in the fragment (#error=...) instead of the query.
  final fragment = Uri.splitQueryString(uri.fragment);
  return _authParameters.any(
    (name) =>
        uri.queryParameters.containsKey(name) || fragment.containsKey(name),
  );
}
