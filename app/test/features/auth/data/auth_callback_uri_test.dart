import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/features/auth/data/auth_callback_uri.dart';

void main() {
  bool check(String link) => isAuthCallbackUri(Uri.parse(link));

  group('isAuthCallbackUri', () {
    test('accepts the mobile link back from an email', () {
      expect(check('rumbo://app/auth-callback?code=abc'), isTrue);
    });

    test('accepts the web link under its base path', () {
      expect(
        check('https://maarino02.github.io/rumbo/auth-callback?code=abc'),
        isTrue,
      );
      expect(check('http://localhost:3000/auth-callback?code=abc'), isTrue);
    });

    test('accepts a trailing slash', () {
      expect(check('rumbo://app/auth-callback/?code=abc'), isTrue);
    });

    test('accepts an error in the query or in the fragment', () {
      expect(check('rumbo://app/auth-callback?error_code=otp_expired'), isTrue);
      expect(check('rumbo://app/auth-callback#error=access_denied'), isTrue);
    });

    test('rejects invitation links, which also carry a code', () {
      expect(check('rumbo://app/invite?code=abc'), isFalse);
      expect(
        check('https://maarino02.github.io/rumbo/invite/?code=abc'),
        isFalse,
      );
    });

    test('rejects the callback without any auth parameter', () {
      expect(check('rumbo://app/auth-callback'), isFalse);
      expect(check('rumbo://app/auth-callback?from=%2Fprofile'), isFalse);
    });

    test('rejects paths that only end like the callback', () {
      expect(check('rumbo://app/not-auth-callback?code=abc'), isFalse);
    });
  });
}
