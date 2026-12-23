import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:rumbo/features/auth/data/auth_repository.dart';
import 'package:rumbo/features/auth/domain/auth_failure.dart';
import 'package:rumbo/features/auth/domain/auth_user.dart';
import 'package:rumbo/features/auth/domain/sign_up_result.dart';
// Supabase has its own AuthUser class; this file uses the app's.
import 'package:supabase_flutter/supabase_flutter.dart' hide AuthUser;

// A fake GoTrueClient: every method returns what each test says with `when`,
// and `verify` checks how it was called. No network involved.
class MockGoTrueClient extends Mock implements GoTrueClient {}

class MockFunctionsClient extends Mock implements FunctionsClient {}

User _user({String id = 'user-1', String email = 'ana@example.com'}) => User(
  id: id,
  email: email,
  appMetadata: const {},
  userMetadata: const {},
  aud: 'authenticated',
  createdAt: '2026-12-02T10:00:00Z',
);

Session _session(User user) =>
    Session(accessToken: 'token', tokenType: 'bearer', user: user);

const _redirectUrl = 'rumbo://app/auth-callback';

void main() {
  late MockGoTrueClient auth;
  late MockFunctionsClient functions;
  late AuthRepository repository;

  // `any()` needs a value of the type to stand for while it records.
  setUpAll(() => registerFallbackValue(UserAttributes()));

  setUp(() {
    auth = MockGoTrueClient();
    functions = MockFunctionsClient();
    repository = AuthRepository(
      auth,
      functions: functions,
      redirectUrl: _redirectUrl,
    );
  });

  group('signUp', () {
    void stubSignUp(AuthResponse response) {
      when(
        () => auth.signUp(
          email: any(named: 'email'),
          password: any(named: 'password'),
          data: any(named: 'data'),
          emailRedirectTo: any(named: 'emailRedirectTo'),
        ),
      ).thenAnswer((_) async => response);
    }

    test('sends the trimmed email, the display name as metadata and the '
        'redirect URL', () async {
      stubSignUp(AuthResponse(user: _user()));

      await repository.signUp(
        email: ' ana@example.com ',
        password: 'password123',
        displayName: ' Ana ',
      );

      verify(
        () => auth.signUp(
          email: 'ana@example.com',
          password: 'password123',
          data: {'display_name': 'Ana'},
          emailRedirectTo: _redirectUrl,
        ),
      ).called(1);
    });

    test('requires confirmation when there is no session', () async {
      stubSignUp(AuthResponse(user: _user()));

      final result = await repository.signUp(
        email: 'ana@example.com',
        password: 'password123',
        displayName: 'Ana',
      );

      expect(result, SignUpResult.confirmationRequired);
    });

    test('adds "from" to the redirect URL', () async {
      stubSignUp(AuthResponse(user: _user()));

      await repository.signUp(
        email: 'ana@example.com',
        password: 'password123',
        displayName: 'Ana',
        from: '/event/abc',
      );

      verify(
        () => auth.signUp(
          email: 'ana@example.com',
          password: 'password123',
          data: {'display_name': 'Ana'},
          emailRedirectTo: 'rumbo://app/auth-callback?from=%2Fevent%2Fabc',
        ),
      ).called(1);
    });

    test('is signed in when there is a session', () async {
      stubSignUp(AuthResponse(session: _session(_user())));

      final result = await repository.signUp(
        email: 'ana@example.com',
        password: 'password123',
        displayName: 'Ana',
      );

      expect(result, SignUpResult.signedIn);
    });
  });

  group('magic link and resend', () {
    When<Future<void>> stubMagicLink() => when(
      () => auth.signInWithOtp(
        email: any(named: 'email'),
        shouldCreateUser: any(named: 'shouldCreateUser'),
        emailRedirectTo: any(named: 'emailRedirectTo'),
      ),
    );

    test('sends a link that cannot create accounts and keeps "from"', () async {
      stubMagicLink().thenAnswer((_) async {});

      await repository.sendMagicLink(
        email: ' ana@example.com ',
        from: '/event/abc',
      );

      verify(
        () => auth.signInWithOtp(
          email: 'ana@example.com',
          shouldCreateUser: false,
          emailRedirectTo: 'rumbo://app/auth-callback?from=%2Fevent%2Fabc',
        ),
      ).called(1);
    });

    test('succeeds for an email without an account, to not reveal it', () {
      stubMagicLink().thenThrow(
        const AuthApiException(
          'Signups not allowed for otp',
          code: 'otp_disabled',
        ),
      );

      expect(repository.sendMagicLink(email: 'nadie@example.com'), completes);
    });

    test('reports any other error', () {
      stubMagicLink().thenThrow(
        const AuthApiException('', code: 'over_email_send_rate_limit'),
      );

      expect(
        repository.sendMagicLink(email: 'ana@example.com'),
        throwsA(AuthFailure.tooManyRequests),
      );
    });

    test('sends the confirmation again with the same redirect', () async {
      when(
        () => auth.resend(
          type: OtpType.signup,
          email: any(named: 'email'),
          emailRedirectTo: any(named: 'emailRedirectTo'),
        ),
      ).thenAnswer((_) async => ResendResponse());

      await repository.resendConfirmation(email: 'ana@example.com ');

      verify(
        () => auth.resend(
          type: OtpType.signup,
          email: 'ana@example.com',
          emailRedirectTo: _redirectUrl,
        ),
      ).called(1);
    });
  });

  group('signIn', () {
    test('signs in with the trimmed email', () async {
      when(
        () => auth.signInWithPassword(
          email: any(named: 'email'),
          password: any(named: 'password'),
        ),
      ).thenAnswer((_) async => AuthResponse(session: _session(_user())));

      await repository.signIn(
        email: 'ana@example.com ',
        password: 'password123',
      );

      verify(
        () => auth.signInWithPassword(
          email: 'ana@example.com',
          password: 'password123',
        ),
      ).called(1);
    });

    // One test per Supabase error, generated from this table.
    final failures = <String, (AuthException, AuthFailure)>{
      'invalid_credentials': (
        const AuthApiException('', code: 'invalid_credentials'),
        AuthFailure.invalidCredentials,
      ),
      'email_not_confirmed': (
        const AuthApiException('', code: 'email_not_confirmed'),
        AuthFailure.emailNotConfirmed,
      ),
      'user_already_exists': (
        const AuthApiException('', code: 'user_already_exists'),
        AuthFailure.userAlreadyExists,
      ),
      'weak_password': (
        const AuthApiException('', code: 'weak_password'),
        AuthFailure.weakPassword,
      ),
      'email_address_invalid': (
        const AuthApiException('', code: 'email_address_invalid'),
        AuthFailure.invalidEmail,
      ),
      'over_request_rate_limit': (
        const AuthApiException('', code: 'over_request_rate_limit'),
        AuthFailure.tooManyRequests,
      ),
      'a network error': (AuthRetryableFetchException(), AuthFailure.network),
      'an unknown code': (
        const AuthApiException('', code: 'something_new'),
        AuthFailure.unknown,
      ),
    };

    for (final MapEntry(key: name, value: (error, failure))
        in failures.entries) {
      test('translates $name into AuthFailure.${failure.name}', () {
        when(
          () => auth.signInWithPassword(
            email: any(named: 'email'),
            password: any(named: 'password'),
          ),
        ).thenThrow(error);

        expect(
          repository.signIn(email: 'ana@example.com', password: 'wrong'),
          throwsA(failure),
        );
      });
    }
  });

  group('deleteAccount', () {
    When<Future<FunctionResponse>> stubDelete() =>
        when(() => functions.invoke('delete-account'));

    test('calls the function, with no body: the token says who', () async {
      stubDelete().thenAnswer((_) async => const FunctionResponse(status: 204));

      await repository.deleteAccount();

      verify(() => functions.invoke('delete-account')).called(1);
      // It does not sign out: the screen does, after stopping what needs a
      // session.
      verifyNever(() => auth.signOut());
    });

    test('without connection, reports a network failure', () {
      stubDelete().thenThrow(const FunctionsFetchException());

      expect(repository.deleteAccount(), throwsA(AuthFailure.network));
    });

    test('an error of the function is reported as unknown', () {
      for (final status in [401, 500]) {
        stubDelete().thenThrow(FunctionsHttpException(status: status));

        expect(repository.deleteAccount(), throwsA(AuthFailure.unknown));
      }
    });
  });

  group('password', () {
    test('the reset link comes back to the screen of the new one', () async {
      when(
        () => auth.resetPasswordForEmail(
          any(),
          redirectTo: any(named: 'redirectTo'),
        ),
      ).thenAnswer((_) async {});

      await repository.sendPasswordReset(email: ' ana@example.com ');

      verify(
        () => auth.resetPasswordForEmail(
          'ana@example.com',
          redirectTo: 'rumbo://app/auth-callback?from=%2Faccount%2Fpassword',
        ),
      ).called(1);
    });

    test('a reset that cannot be sent is reported', () {
      when(
        () => auth.resetPasswordForEmail(
          any(),
          redirectTo: any(named: 'redirectTo'),
        ),
      ).thenThrow(
        const AuthApiException('', code: 'over_email_send_rate_limit'),
      );

      expect(
        repository.sendPasswordReset(email: 'ana@example.com'),
        throwsA(AuthFailure.tooManyRequests),
      );
    });

    When<Future<UserResponse>> stubUpdate() =>
        when(() => auth.updateUser(any()));

    test('changes it, and then signs out the other devices', () async {
      stubUpdate().thenAnswer((_) async => UserResponse.fromJson({}));
      when(() => auth.signOut(scope: SignOutScope.others))
          .thenAnswer((_) async {});

      await repository.updatePassword('nueva-clave');

      final attributes =
          verify(() => auth.updateUser(captureAny())).captured.single
              as UserAttributes;
      expect(attributes.toJson(), {'password': 'nueva-clave'});
      verify(() => auth.signOut(scope: SignOutScope.others)).called(1);
      // Never this device: the user stays signed in.
      verifyNever(() => auth.signOut());
    });

    test('a failed sign-out of the others does not undo the change', () async {
      stubUpdate().thenAnswer((_) async => UserResponse.fromJson({}));
      when(() => auth.signOut(scope: SignOutScope.others))
          .thenThrow(AuthRetryableFetchException());

      await expectLater(repository.updatePassword('nueva-clave'), completes);
    });

    test(
      'the same password as now is reported, and signs out nobody',
      () async {
        stubUpdate().thenThrow(
          const AuthApiException('', code: 'same_password'),
        );

        await expectLater(
          repository.updatePassword('la-de-siempre'),
          throwsA(AuthFailure.samePassword),
        );
        verifyNever(() => auth.signOut(scope: SignOutScope.others));
      },
    );
  });

  test('signOut signs out of Supabase', () async {
    when(() => auth.signOut()).thenAnswer((_) async {});

    await repository.signOut();

    verify(() => auth.signOut()).called(1);
  });

  test('signOut does not fail when the server cannot be reached', () async {
    // Supabase has already removed the local session when this happens.
    when(() => auth.signOut()).thenThrow(AuthRetryableFetchException());

    await expectLater(repository.signOut(), completes);
  });

  test('currentUser translates the Supabase user', () {
    when(() => auth.currentUser).thenReturn(_user());

    expect(
      repository.currentUser,
      const AuthUser(id: 'user-1', email: 'ana@example.com'),
    );
  });

  group('authStateChanges', () {
    late StreamController<AuthState> events;

    setUp(() {
      events = StreamController<AuthState>();
      when(() => auth.onAuthStateChange).thenAnswer((_) => events.stream);
    });

    tearDown(() => events.close());

    test('emits the user on each change and skips repeated users', () {
      final user = _user();
      expect(
        repository.authStateChanges(),
        emitsInOrder([
          null,
          const AuthUser(id: 'user-1', email: 'ana@example.com'),
          null,
        ]),
      );

      events
        ..add(const AuthState(AuthChangeEvent.initialSession, null))
        ..add(AuthState(AuthChangeEvent.signedIn, _session(user)))
        // A token refresh: same user, nothing new to emit.
        ..add(AuthState(AuthChangeEvent.tokenRefreshed, _session(user)))
        ..add(const AuthState(AuthChangeEvent.signedOut, null));
    });

    test('drops Supabase errors and keeps the session', () {
      expect(
        repository.authStateChanges(),
        emitsInOrder([
          const AuthUser(id: 'user-1', email: 'ana@example.com'),
          null,
        ]),
      );

      events
        ..add(AuthState(AuthChangeEvent.signedIn, _session(_user())))
        ..addError(AuthRetryableFetchException())
        ..add(const AuthState(AuthChangeEvent.signedOut, null));
    });
  });

  group('callbackFailures', () {
    late StreamController<AuthState> events;

    setUp(() {
      events = StreamController<AuthState>();
      when(() => auth.onAuthStateChange).thenAnswer((_) => events.stream);
    });

    tearDown(() => events.close());

    test('reports a failed link exchange and ignores the rest', () {
      expect(
        repository.callbackFailures(),
        emitsInOrder([AuthFailure.invalidLink, emitsDone]),
      );

      events
        ..add(const AuthState(AuthChangeEvent.initialSession, null))
        // Offline: Supabase retries, it says nothing about the link.
        ..addError(AuthRetryableFetchException())
        // What Supabase throws when the code verifier is missing.
        ..addError(
          const AuthException(
            'Code verifier could not be found in local storage.',
          ),
        );
      unawaited(events.close());
    });
  });

  group('callbackUrlFailure', () {
    AuthFailure? failureOf(String url) =>
        AuthRepository.callbackUrlFailure(Uri.parse(url));

    test('accepts a link with a code', () {
      expect(failureOf('/auth-callback?code=abc'), isNull);
    });

    test('rejects an expired link and a link without a code', () {
      expect(
        failureOf(
          '/auth-callback?error=access_denied&error_code=otp_expired'
          '&error_description=Email+link+is+invalid+or+has+expired',
        ),
        AuthFailure.invalidLink,
      );
      expect(failureOf('/auth-callback'), AuthFailure.invalidLink);
    });
  });
}
