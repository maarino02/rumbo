/// URL paths of the app, in one place so a typo is a compile error and not a
/// broken link.
///
/// `abstract final` means the class can be neither instantiated nor
/// extended: it is only a namespace for the constants.
abstract final class AppRoutes {
  static const home = '/';
  static const login = '/login';
  static const register = '/register';

  /// Routes that can be opened without a session.
  static const public = {login, register};

  /// [path] with the `from` query parameter, when there is one: the location
  /// to go back to after signing in.
  static String withFrom(String path, String? from) => Uri(
    path: path,
    queryParameters: from == null ? null : {'from': from},
  ).toString();
}
