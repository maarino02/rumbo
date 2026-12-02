import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rumbo/features/auth/data/auth_repository.dart';
import 'package:rumbo/features/auth/domain/auth_failure.dart';
import 'package:rumbo/features/auth/domain/auth_user.dart';

/// The session as the screens and the router see it: loading until Supabase
/// reports the restored session, then the signed-in user or `null`.
final authStateProvider = StreamProvider<AuthUser?>(
  (ref) => ref.watch(authRepositoryProvider).authStateChanges(),
);

/// The last failure of an email link, for the `/auth-callback` screen.
final authCallbackFailureProvider = StreamProvider<AuthFailure>(
  (ref) => ref.watch(authRepositoryProvider).callbackFailures(),
);
