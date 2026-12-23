/// Why an authentication request failed.
///
/// The repository translates every Supabase error into one of these values,
/// so the screens can show a message for each case with an exhaustive
/// `switch` and never parse error strings.
enum AuthFailure implements Exception {
  /// Wrong email or password.
  invalidCredentials,

  /// The account exists but its email address has not been confirmed yet.
  emailNotConfirmed,

  /// Sign-up with an email that already has an account. Only reported when
  /// email confirmation is disabled; with it enabled, Supabase hides it.
  userAlreadyExists,

  /// The password does not meet the minimum requirements.
  weakPassword,

  /// A new password that is the same as the current one.
  samePassword,

  /// The email address is not valid.
  invalidEmail,

  /// Too many requests or emails in a short time.
  tooManyRequests,

  /// An email link that is expired, already used, or opened on another
  /// device or browser than the one that asked for it (the PKCE flow needs
  /// a secret kept where the link was requested).
  invalidLink,

  /// The server could not be reached.
  network,

  /// Any other error.
  unknown,
}
