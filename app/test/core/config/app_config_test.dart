import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/core/config/app_config.dart';

void main() {
  group('AppConfig.validate', () {
    test('accepts a URL and a publishable key', () {
      expect(
        () => AppConfig.validate(
          url: 'http://127.0.0.1:54321',
          publishableKey: 'sb_publishable_abc',
          redirectUrlWeb: 'http://localhost:3000/auth-callback',
          web: 'http://localhost:3000',
        ),
        returnsNormally,
      );
    });

    test('fails when the app is built without configuration', () {
      // `flutter test` runs without --dart-define-from-file, so the compiled
      // values are empty, as in a build that forgot the flag.
      expect(AppConfig.validate, throwsStateError);
    });

    test('rejects a secret key', () {
      expect(
        () => AppConfig.validate(
          url: 'https://example.supabase.co',
          publishableKey: 'sb_secret_abc',
          redirectUrlWeb: 'http://localhost:3000/auth-callback',
          web: 'http://localhost:3000',
        ),
        throwsStateError,
      );
    });

    test('fails without the web redirect URL', () {
      expect(
        () => AppConfig.validate(
          url: 'http://127.0.0.1:54321',
          publishableKey: 'sb_publishable_abc',
          redirectUrlWeb: '',
          web: 'http://localhost:3000',
        ),
        throwsStateError,
      );
    });

    test('rejects a missing or malformed web URL', () {
      for (final web in [
        '',
        'maarino02.github.io/rumbo',
        'ftp://example.com',
        'https://maarino02.github.io/rumbo/',
      ]) {
        expect(
          () => AppConfig.validate(
            url: 'http://127.0.0.1:54321',
            publishableKey: 'sb_publishable_abc',
            redirectUrlWeb: 'http://localhost:3000/auth-callback',
            web: web,
          ),
          throwsStateError,
          reason: web,
        );
      }
    });
  });
}
