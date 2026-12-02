import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rumbo/features/auth/data/auth_repository.dart';
import 'package:rumbo/features/auth/domain/auth_failure.dart';
import 'package:rumbo/features/auth/domain/auth_user.dart';

/// The session as the screens and the router see it: loading until Supabase
/// reports the restored session, then the signed-in user or `null`.
final authStateProvider = StreamProvider<AuthUser?>(
  (ref) => ref.watch(authRepositoryProvider).authStateChanges(),
);

/// The signed-in user right now, without a loading state: the session
/// stream once it has emitted and, until then, the session restored by
/// `Supabase.initialize` at startup (the same idea as in the router).
final currentUserProvider = Provider<AuthUser?>((ref) {
  return switch (ref.watch(authStateProvider)) {
    AsyncData(:final value) => value,
    _ => ref.watch(authRepositoryProvider).currentUser,
  };
});

/// The last failure of an email link, for the `/auth-callback` screen.
final authCallbackFailureProvider = StreamProvider<AuthFailure>(
  (ref) => ref.watch(authRepositoryProvider).callbackFailures(),
);
