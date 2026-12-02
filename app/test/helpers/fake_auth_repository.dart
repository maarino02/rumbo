import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mocktail/mocktail.dart';
import 'package:rumbo/app/app.dart';
import 'package:rumbo/features/auth/data/auth_repository.dart';
import 'package:rumbo/features/auth/domain/auth_user.dart';

const testUser = AuthUser(id: 'user-1', email: 'ana@example.com');

/// An in-memory [AuthRepository] for widget tests: starts with [user] and
/// lets the test sign in and out with [emit].
///
/// `Fake` (from mocktail) throws for any member not written here, so a test
/// that calls something unexpected fails loudly.
class FakeAuthRepository extends Fake implements AuthRepository {
  FakeAuthRepository({this._user});

  AuthUser? _user;
  final _changes = StreamController<AuthUser?>.broadcast();

  @override
  AuthUser? get currentUser => _user;

  @override
  Stream<AuthUser?> authStateChanges() => _changes.stream;

  /// Simulates a sign-in (a user) or a sign-out (`null`).
  void emit(AuthUser? user) {
    _user = user;
    _changes.add(user);
  }

  Future<void> close() => _changes.close();
}

/// The whole app, as in main.dart, with [repository] instead of Supabase.
ProviderScope appWith(FakeAuthRepository repository) => ProviderScope(
  overrides: [authRepositoryProvider.overrideWithValue(repository)],
  child: const RumboApp(),
);
