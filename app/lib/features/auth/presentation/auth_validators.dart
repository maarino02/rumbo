/// Validation of the sign-in and sign-up forms.
///
/// The same rules as Supabase Auth and the `profiles` table, checked in the
/// app only to give feedback before sending: the server still has the last
/// word. Each function returns the error to show, or `null` if valid, which is
/// what `TextFormField.validator` expects.
library;

/// Same value as `minimum_password_length` in Supabase Auth.
const minPasswordLength = 8;

/// Same limit as the `display_name` check in `profiles`.
const maxDisplayNameLength = 50;

// Something before and after the @, and a dot in the domain. Deliberately
// loose: the confirmation email is the real check.
final _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

String? validateEmail(String? value) {
  final email = value?.trim() ?? '';
  if (email.isEmpty) return 'Escribe tu correo';
  if (!_emailPattern.hasMatch(email)) return 'Escribe un correo válido';
  return null;
}

/// For signing in: the rules may have changed since the account was created,
/// so any non-empty password is sent.
String? validatePassword(String? value) {
  if (value == null || value.isEmpty) return 'Escribe tu contraseña';
  return null;
}

/// For signing up.
String? validateNewPassword(String? value) {
  if (value == null || value.length < minPasswordLength) {
    return 'Usa al menos $minPasswordLength caracteres';
  }
  return null;
}

String? validateDisplayName(String? value) {
  final name = value?.trim() ?? '';
  if (name.isEmpty) return 'Escribe tu nombre';
  // `runes` counts Unicode code points, like `char_length` in PostgreSQL.
  // `length` would count UTF-16 units, so an emoji would count as 2.
  if (name.runes.length > maxDisplayNameLength) {
    return 'Usa como máximo $maxDisplayNameLength caracteres';
  }
  return null;
}
