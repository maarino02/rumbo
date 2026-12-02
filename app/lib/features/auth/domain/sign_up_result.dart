/// What happened after a successful sign-up.
enum SignUpResult {
  /// The account was created and the user is signed in.
  signedIn,

  /// The account needs email confirmation before the first sign-in.
  ///
  /// Also returned when the email already has an account: with confirmation
  /// enabled, Supabase does not reveal which emails are registered.
  confirmationRequired,
}
