/// URL paths of the app, in one place so a typo is a compile error and not a
/// broken link.
///
/// `abstract final` means the class can be neither instantiated nor
/// extended: it is only a namespace for the constants.
abstract final class AppRoutes {
  static const home = '/';
  static const profile = '/profile';
  static const newEvent = '/events/new';

  /// The detail of an event.
  static String event(String id) => '/events/$id';

  /// The form to edit an event.
  static String editEvent(String id) => '/events/$id/edit';
  static const login = '/login';
  static const register = '/register';
  static const magicLink = '/magic-link';

  /// Where links in Supabase emails bring the user back to, with a `code` to
  /// exchange for a session. Must match `AUTH_REDIRECT_URL_WEB` and
  /// `AppConfig.authRedirectUrlMobile`.
  static const authCallback = '/auth-callback';

  /// Routes that can be opened without a session. Once signed in, the
  /// router leaves them for `from` or home.
  static const public = {login, register, magicLink, authCallback};

  /// [path] with the `from` query parameter, when there is one: the location
  /// to go back to after signing in.
  static String withFrom(String path, String? from) => Uri(
    path: path,
    queryParameters: from == null ? null : {'from': from},
  ).toString();
}
