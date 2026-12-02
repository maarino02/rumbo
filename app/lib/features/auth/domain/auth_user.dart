import 'package:flutter/foundation.dart';

/// The signed-in user, as the rest of the app sees it.
///
/// Only the fields the app needs, so screens and tests never depend on the
/// Supabase `User` type. The profile (display name, avatar) lives in
/// `profiles`, not here.
@immutable
class AuthUser {
  const AuthUser({required this.id, required this.email});

  final String id;
  final String email;

  // Two instances with the same values are equal, like a Python dataclass.
  // Without this, Dart compares by identity, and the session stream would
  // report a "new" user on every token refresh.
  @override
  bool operator ==(Object other) =>
      other is AuthUser && other.id == id && other.email == email;

  @override
  int get hashCode => Object.hash(id, email);

  @override
  String toString() => 'AuthUser(id: $id, email: $email)';
}
