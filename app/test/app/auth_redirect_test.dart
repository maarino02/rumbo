import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/app/auth_redirect.dart';

String? redirect({required bool signedIn, required String location}) =>
    authRedirect(signedIn: signedIn, location: Uri.parse(location));

void main() {
  group('signed out', () {
    test('goes from home to sign-in without "from"', () {
      expect(redirect(signedIn: false, location: '/'), '/login');
    });

    test('goes to sign-in and remembers the original location', () {
      final target = redirect(signedIn: false, location: '/event/abc?tab=map');

      final uri = Uri.parse(target!);
      expect(uri.path, '/login');
      expect(uri.queryParameters['from'], '/event/abc?tab=map');
    });

    test('stays on the sign-in and sign-up screens', () {
      expect(redirect(signedIn: false, location: '/login'), isNull);
      expect(redirect(signedIn: false, location: '/register'), isNull);
    });

    test('waits on the email link callback while the code is exchanged', () {
      expect(
        redirect(signedIn: false, location: '/auth-callback?code=abc'),
        isNull,
      );
    });
  });

  group('the invitation', () {
    test('is never redirected, with or without a session', () {
      for (final signedIn in [false, true]) {
        expect(
          redirect(signedIn: signedIn, location: '/invite?code=a'),
          isNull,
        );
        // As shared: with a trailing slash.
        expect(
          redirect(signedIn: signedIn, location: '/invite/?code=a'),
          isNull,
        );
      }
    });

    test('is where sign-in goes back to', () {
      final login = Uri(
        path: '/login',
        queryParameters: {'from': '/invite?code=a'},
      );

      expect(
        redirect(signedIn: true, location: login.toString()),
        '/invite?code=a',
      );
    });
  });

  group('signed in', () {
    test('stays on private routes', () {
      expect(redirect(signedIn: true, location: '/'), isNull);
      expect(redirect(signedIn: true, location: '/event/abc'), isNull);
    });

    test('leaves the sign-in and sign-up screens for home', () {
      expect(redirect(signedIn: true, location: '/login'), '/');
      expect(redirect(signedIn: true, location: '/register'), '/');
      expect(redirect(signedIn: true, location: '/auth-callback?code=a'), '/');
    });

    test('goes back to "from"', () {
      final login = Uri(
        path: '/login',
        queryParameters: {'from': '/event/abc?tab=map'},
      );

      expect(
        redirect(signedIn: true, location: login.toString()),
        '/event/abc?tab=map',
      );
    });

    // Each value would take the user out of the app or back to sign-in.
    for (final from in [
      'https://evil.example',
      '//evil.example',
      'evil.example',
      '/login',
    ]) {
      test('ignores "from" = $from', () {
        final login = Uri(path: '/login', queryParameters: {'from': from});

        expect(redirect(signedIn: true, location: login.toString()), '/');
      });
    }
  });
}
