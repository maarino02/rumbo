import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/features/auth/presentation/auth_validators.dart';

void main() {
  group('validateEmail', () {
    test('accepts an address, ignoring spaces at the ends', () {
      expect(validateEmail('ana@example.com'), isNull);
      expect(validateEmail('  ana@example.com '), isNull);
    });

    test('rejects empty and malformed addresses', () {
      for (final email in [
        null,
        '',
        '   ',
        'ana',
        'ana@',
        'ana@example',
        '@example.com',
        'ana maria@example.com',
      ]) {
        expect(validateEmail(email), isNotNull, reason: '"$email"');
      }
    });
  });

  test('validatePassword only requires a password', () {
    expect(validatePassword('x'), isNull);
    expect(validatePassword(''), isNotNull);
    expect(validatePassword(null), isNotNull);
  });

  test('validateNewPassword requires the minimum length of Supabase', () {
    expect(validateNewPassword('a' * minPasswordLength), isNull);
    expect(validateNewPassword('a' * (minPasswordLength - 1)), isNotNull);
  });

  group('validateDisplayName', () {
    test('requires a name that is not only spaces', () {
      expect(validateDisplayName('Ana'), isNull);
      expect(validateDisplayName('   '), isNotNull);
      expect(validateDisplayName(null), isNotNull);
    });

    test('counts characters like PostgreSQL, not UTF-16 units', () {
      // Each emoji is 1 character for char_length but 2 units for length.
      final fifty = '🙂' * maxDisplayNameLength;
      expect(fifty.length, maxDisplayNameLength * 2);

      expect(validateDisplayName(fifty), isNull);
      expect(validateDisplayName('$fifty🙂'), isNotNull);
    });

    test('ignores spaces at the ends when counting', () {
      expect(validateDisplayName('  ${'a' * maxDisplayNameLength}  '), isNull);
    });
  });
}
