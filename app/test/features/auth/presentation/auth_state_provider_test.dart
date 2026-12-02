import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:rumbo/features/auth/data/auth_repository.dart';
import 'package:rumbo/features/auth/domain/auth_user.dart';
import 'package:rumbo/features/auth/presentation/auth_state_provider.dart';

class MockAuthRepository extends Mock implements AuthRepository {}

void main() {
  test('is loading until the first event and then holds the user', () async {
    final changes = StreamController<AuthUser?>();
    addTearDown(changes.close);
    final repository = MockAuthRepository();
    when(repository.authStateChanges).thenAnswer((_) => changes.stream);

    // A container is the ProviderScope of a test without widgets.
    final container = ProviderContainer.test(
      overrides: [authRepositoryProvider.overrideWithValue(repository)],
    );

    // Listen as a screen or the router would: in Riverpod 3, a provider with
    // no listeners is paused and its stream does not deliver events.
    final subscription = container.listen(authStateProvider, (_, _) {});
    addTearDown(subscription.close);

    expect(subscription.read(), isA<AsyncLoading<AuthUser?>>());

    const user = AuthUser(id: 'user-1', email: 'ana@example.com');
    changes.add(user);

    // Wait for the stream to deliver the event.
    await pumpEventQueue();
    expect(subscription.read(), const AsyncData<AuthUser?>(user));
  });
}
