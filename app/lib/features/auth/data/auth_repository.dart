import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rumbo/core/config/app_config.dart';
import 'package:rumbo/core/data/supabase_client_provider.dart';
import 'package:rumbo/features/auth/domain/auth_failure.dart';
import 'package:rumbo/features/auth/domain/auth_user.dart';
import 'package:rumbo/features/auth/domain/sign_up_result.dart';
// Supabase has its own AuthUser class; this file uses the app's.
import 'package:supabase_flutter/supabase_flutter.dart' hide AuthUser;

final authRepositoryProvider = Provider<AuthRepository>(
  (ref) => AuthRepository(
    ref.watch(supabaseClientProvider).auth,
    redirectUrl: AppConfig.authRedirectUrl,
  ),
);

/// Email and password authentication with Supabase Auth.
///
/// The only class of the feature that knows about Supabase: it returns
/// [AuthUser] and throws [AuthFailure], never the SDK types.
class AuthRepository {
  AuthRepository(this._auth, {required this._redirectUrl});

  final GoTrueClient _auth;

  /// Where the links in Supabase emails bring the user back to: the
  /// `/auth-callback` route of the web app or of the mobile app.
  final String _redirectUrl;

  /// The signed-in user, or `null` when nobody is signed in.
  AuthUser? get currentUser => _toAuthUser(_auth.currentUser);

  /// Emits the current user first and then every sign-in and sign-out.
  ///
  /// Supabase also emits an error when it cannot refresh the token, for
  /// example without connectivity. The session is still valid and the SDK
  /// retries, so those errors are dropped here: only a sign-out ends it.
  Stream<AuthUser?> authStateChanges() => _auth.onAuthStateChange
      .map((state) => _toAuthUser(state.session?.user))
      .handleError((Object _) {}, test: (error) => error is AuthException)
      // Token refreshes emit the same user again; skip them.
      .distinct();

  /// Failures of email links, for the `/auth-callback` screen.
  ///
  /// When the app is opened from a link, Supabase exchanges the code in it
  /// for a session on its own, and reports a failure only as an error of
  /// [GoTrueClient.onAuthStateChange]. That stream replays past events, so
  /// a failure that happened at startup (on the web) also arrives.
  Stream<AuthFailure> callbackFailures() =>
      _auth.onAuthStateChange
      // Turns every error into a value and drops the rest of the events.
      .transform(
        StreamTransformer<AuthState, AuthFailure>.fromHandlers(
          handleData: (_, _) {},
          handleError: (error, stackTrace, sink) {
            // Network errors are retried by Supabase; they are not a bad link.
            if (error is AuthException &&
                error is! AuthRetryableFetchException) {
              sink.add(AuthFailure.invalidLink);
            }
          },
        ),
      );

  /// Checks the URL of `/auth-callback` before any exchange: Supabase
  /// redirects with `error_code` (for example, `otp_expired`) when the link
  /// is expired or used, and a valid link always carries a `code`.
  static AuthFailure? callbackUrlFailure(Uri uri) {
    final parameters = uri.queryParameters;
    if (parameters.containsKey('error') ||
        parameters.containsKey('error_code') ||
        !parameters.containsKey('code')) {
      return AuthFailure.invalidLink;
    }
    return null;
  }

  /// Creates an account. [displayName] is stored in the user metadata, where
  /// the `handle_new_user` trigger reads it to create the profile.
  Future<SignUpResult> signUp({
    required String email,
    required String password,
    required String displayName,
  }) => _guard(() async {
    final response = await _auth.signUp(
      email: email.trim(),
      password: password,
      data: {'display_name': displayName.trim()},
      // The confirmation link comes back to the app, which signs in.
      emailRedirectTo: _redirectUrl,
    );
    // With email confirmation enabled there is a user but no session yet.
    return response.session == null
        ? SignUpResult.confirmationRequired
        : SignUpResult.signedIn;
  });

  Future<void> signIn({required String email, required String password}) =>
      _guard(
        () => _auth.signInWithPassword(email: email.trim(), password: password),
      );

  /// Signs out on this device only; other devices keep their sessions.
  ///
  /// Never fails: Supabase removes the local session first and only then
  /// tells the server. If that request fails (for example, offline), the
  /// device is already signed out; the server-side session just expires
  /// on its own.
  Future<void> signOut() async {
    try {
      await _auth.signOut();
    } on AuthException {
      // Nothing to tell the user: the sign-out on this device worked.
    }
  }

  /// Runs [action] and translates any Supabase error into an [AuthFailure].
  Future<T> _guard<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on AuthException catch (error, stackTrace) {
      // Keeps the original stack trace, so a crash report points to the
      // Supabase call and not to this line.
      Error.throwWithStackTrace(_toFailure(error), stackTrace);
    }
  }

  static AuthUser? _toAuthUser(User? user) =>
      user == null ? null : AuthUser(id: user.id, email: user.email ?? '');

  // Error codes: https://supabase.com/docs/guides/auth/debugging/error-codes
  static AuthFailure _toFailure(AuthException error) {
    if (error is AuthRetryableFetchException) return AuthFailure.network;
    return switch (error.code) {
      'invalid_credentials' => AuthFailure.invalidCredentials,
      'email_not_confirmed' => AuthFailure.emailNotConfirmed,
      'user_already_exists' || 'email_exists' => AuthFailure.userAlreadyExists,
      'weak_password' => AuthFailure.weakPassword,
      'email_address_invalid' ||
      'validation_failed' => AuthFailure.invalidEmail,
      'over_email_send_rate_limit' ||
      'over_request_rate_limit' => AuthFailure.tooManyRequests,
      _ => AuthFailure.unknown,
    };
  }
}
