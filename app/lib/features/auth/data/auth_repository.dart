import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rumbo/app/routes.dart';
import 'package:rumbo/core/config/app_config.dart';
import 'package:rumbo/core/data/supabase_client_provider.dart';
import 'package:rumbo/features/auth/domain/auth_failure.dart';
import 'package:rumbo/features/auth/domain/auth_user.dart';
import 'package:rumbo/features/auth/domain/sign_up_result.dart';
// Supabase has its own AuthUser class; this file uses the app's.
import 'package:supabase_flutter/supabase_flutter.dart' hide AuthUser;

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  final client = ref.watch(supabaseClientProvider);
  return AuthRepository(
    client.auth,
    functions: client.functions,
    redirectUrl: AppConfig.authRedirectUrl,
  );
});

/// Email and password authentication with Supabase Auth.
///
/// The only class of the feature that knows about Supabase: it returns
/// [AuthUser] and throws [AuthFailure], never the SDK types.
class AuthRepository {
  AuthRepository(
    this._auth, {
    required this._functions,
    required this._redirectUrl,
  });

  final GoTrueClient _auth;

  /// For the Edge Function that deletes the account: it needs the secret
  /// key, which is never in the app.
  final FunctionsClient _functions;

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
  /// the `handle_new_user` trigger reads it to create the profile. [from] is
  /// where the confirmation link takes the user after signing in.
  Future<SignUpResult> signUp({
    required String email,
    required String password,
    required String displayName,
    String? from,
  }) => _guard(() async {
    final response = await _auth.signUp(
      email: email.trim(),
      password: password,
      data: {'display_name': displayName.trim()},
      // The confirmation link comes back to the app, which signs in.
      emailRedirectTo: _redirectTo(from),
    );
    // With email confirmation enabled there is a user but no session yet.
    return response.session == null
        ? SignUpResult.confirmationRequired
        : SignUpResult.signedIn;
  });

  /// Sends the sign-up confirmation email again.
  Future<void> resendConfirmation({required String email, String? from}) =>
      _guard(
        () => _auth.resend(
          type: OtpType.signup,
          email: email.trim(),
          emailRedirectTo: _redirectTo(from),
        ),
      );

  /// Emails a link that signs in without a password ("magic link").
  ///
  /// Only for existing accounts: sign-up asks for a name, so the link never
  /// creates one. An email without an account fails in Supabase
  /// (`otp_disabled`), but here it succeeds as if the email had been sent:
  /// otherwise anyone could find out which emails are registered.
  Future<void> sendMagicLink({required String email, String? from}) =>
      _guard(() async {
        try {
          await _auth.signInWithOtp(
            email: email.trim(),
            shouldCreateUser: false,
            emailRedirectTo: _redirectTo(from),
          );
        } on AuthException catch (error) {
          if (error.code != 'otp_disabled') rethrow;
        }
      });

  /// Emails a link to choose a new password. The link signs in, like the
  /// magic link, and the router then opens [AppRoutes.newPassword].
  ///
  /// Supabase answers the same whether the email has an account or not, so
  /// nobody can find out which emails are registered.
  Future<void> sendPasswordReset({required String email}) => _guard(
    () => _auth.resetPasswordForEmail(
      email.trim(),
      redirectTo: _redirectTo(AppRoutes.newPassword),
    ),
  );

  /// Changes the password of the signed-in user, and then signs out the
  /// other devices: whoever knew the old password loses the account.
  ///
  /// Signing them out revokes their refresh tokens at once; an access token
  /// they already have still works until it expires, within an hour. If that
  /// second request fails, the password is changed anyway, so it is not
  /// reported: the other sessions then end with that hour or the next sign-out.
  Future<void> updatePassword(String password) => _guard(() async {
    await _auth.updateUser(UserAttributes(password: password));
    try {
      await _auth.signOut(scope: SignOutScope.others);
    } on AuthException {
      // The password, which matters most, is already changed.
    }
  });

  Future<void> signIn({required String email, required String password}) =>
      _guard(
        () => _auth.signInWithPassword(email: email.trim(), password: password),
      );

  /// Deletes the account of the signed-in user with everything that belongs
  /// to them (ADR-0011). The events they organize go to the member who has
  /// been there longest. The user stays signed in on this device: call
  /// [signOut] afterwards.
  ///
  /// It goes through the `delete-account` Edge Function, which takes the user
  /// from the token, never from the request.
  Future<void> deleteAccount() async {
    try {
      await _functions.invoke('delete-account');
    } on FunctionsFetchException catch (_, stackTrace) {
      // Before FunctionException, which it extends: the request never reached
      // the function.
      Error.throwWithStackTrace(AuthFailure.network, stackTrace);
    } on FunctionException catch (_, stackTrace) {
      // The function answered with an error (401 or 500): nothing changed.
      Error.throwWithStackTrace(AuthFailure.unknown, stackTrace);
    } on Exception catch (_, stackTrace) {
      // Anything else comes from the HTTP request itself.
      Error.throwWithStackTrace(AuthFailure.network, stackTrace);
    }
  }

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

  /// The redirect URL, with [from] in its query so the router goes there once
  /// signed in. Supabase keeps the query and adds the `code`.
  String _redirectTo(String? from) => from == null
      ? _redirectUrl
      : Uri.parse(_redirectUrl)
            .replace(queryParameters: {'from': from})
            .toString();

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
      'same_password' => AuthFailure.samePassword,
      'email_address_invalid' ||
      'validation_failed' => AuthFailure.invalidEmail,
      'over_email_send_rate_limit' ||
      'over_request_rate_limit' => AuthFailure.tooManyRequests,
      _ => AuthFailure.unknown,
    };
  }
}
