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

  /// The form to create an event that repeats the event [id] (ADR-0010).
  static String repeatEvent(String id) =>
      Uri(path: newEvent, queryParameters: {'repeat': id}).toString();

  /// Where the notification of a repetition leads: the invitation to the new
  /// event [id], whose code the app asks for first. The address is also in
  /// `send-notifications` and in the service worker of the web.
  static String joinRepeat(String id) => '/join/$id';

  /// The map with the attendees on their way to an event.
  static String liveMap(String id) => '/events/$id/live';

  /// The chat of an event.
  static String chat(String id) => '/events/$id/chat';

  /// The form to open a poll of [kind] (`date` or `place`, as
  /// `PollKind.dbValue`) in an event.
  static String newPoll(String id, String kind) => Uri(
    path: '/events/$id/polls/new',
    queryParameters: {'kind': kind},
  ).toString();

  /// Where invitation links lead, with the code in the `code` query
  /// parameter. Shared links end in `/invite/`: the router ignores the
  /// trailing slash.
  static const invite = '/invite';

  /// [invite] with its code.
  static String inviteWithCode(String code) =>
      Uri(path: invite, queryParameters: {'code': code}).toString();
  static const login = '/login';
  static const register = '/register';
  static const magicLink = '/magic-link';

  /// Asks for the link to choose a new password.
  static const forgotPassword = '/forgot-password';

  /// Choose a new password, signed in: from the profile, or from the link
  /// of [forgotPassword].
  static const newPassword = '/account/password';

  /// Where links in Supabase emails bring the user back to, with a `code` to
  /// exchange for a session. Must match `AUTH_REDIRECT_URL_WEB` and
  /// `AppConfig.authRedirectUrlMobile`.
  static const authCallback = '/auth-callback';

  /// Routes that can be opened without a session. Once signed in, the
  /// router leaves them for `from` or home.
  static const public = {
    login,
    register,
    magicLink,
    forgotPassword,
    authCallback,
  };

  /// Routes for everyone, with or without a session: the router never
  /// redirects them. An invitation opened in a browser without a session
  /// must still offer to open the app, where the session is.
  static const open = {invite};

  /// [path] with the `from` query parameter, when there is one: the location
  /// to go back to after signing in.
  static String withFrom(String path, String? from) => Uri(
    path: path,
    queryParameters: from == null ? null : {'from': from},
  ).toString();
}
