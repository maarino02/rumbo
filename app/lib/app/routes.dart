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
}
