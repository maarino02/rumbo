import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/features/auth/data/auth_repository.dart';
import 'package:rumbo/features/profile/data/profile_repository.dart';
import 'package:rumbo/features/profile/domain/profile.dart';
import 'package:rumbo/features/profile/domain/profile_failure.dart';
import 'package:rumbo/features/profile/presentation/profile_provider.dart';

import '../../../helpers/fake_auth_repository.dart';
import '../../../helpers/fake_profile_repository.dart';

void main() {
  late FakeAuthRepository auth;
  late FakeProfileRepository profiles;
  late ProviderContainer container;

  setUp(() {
    auth = FakeAuthRepository(user: testUser);
    profiles = FakeProfileRepository();
    container = ProviderContainer.test(
      overrides: [
        authRepositoryProvider.overrideWithValue(auth),
        profileRepositoryProvider.overrideWithValue(profiles),
      ],
    );
    // Listen, as a screen would: Riverpod pauses providers nobody listens to.
    container.listen(profileProvider, (_, _) {});
  });

  tearDown(() => auth.close());

  Future<Profile?> profile() => container.read(profileProvider.future);

  test('loads the profile of the signed-in user', () async {
    expect(await profile(), testProfile);
    expect(profiles.fetches, ['user-1']);
  });

  test('is null after signing out and reloads on the next sign-in', () async {
    await profile();

    auth.emit(null);
    await pumpEventQueue();
    expect(await profile(), isNull);

    auth.emit(testUser);
    await pumpEventQueue();
    expect(await profile(), testProfile);
    expect(profiles.fetches, ['user-1', 'user-1']);
  });

  test('rename replaces the profile', () async {
    await profile();

    await container.read(profileProvider.notifier).rename(' Ana María ');

    expect((await profile())!.displayName, 'Ana María');
  });

  test('a failed rename keeps the previous profile', () async {
    await profile();
    profiles.failure = ProfileFailure.network;

    await expectLater(
      container.read(profileProvider.notifier).rename('Ana María'),
      throwsA(ProfileFailure.network),
    );
    expect(container.read(profileProvider).value, testProfile);
  });

  test('setAvatar and removeAvatar replace the profile', () async {
    await profile();
    final notifier = container.read(profileProvider.notifier);

    await notifier.setAvatar(Uint8List.fromList([0xFF, 0xD8, 0xFF]));
    final withPhoto = (await profile())!;
    expect(withPhoto.avatarPath, 'user-1/avatar');
    expect(withPhoto.updatedAt.isAfter(testProfile.updatedAt), isTrue);

    await notifier.removeAvatar();
    expect((await profile())!.avatarPath, isNull);
  });

  test('a new photo gets a new URL key', () async {
    await profile();
    await container
        .read(profileProvider.notifier)
        .setAvatar(Uint8List.fromList([0xFF, 0xD8, 0xFF]));
    final first = (await profile())!;
    await container
        .read(profileProvider.notifier)
        .setAvatar(Uint8List.fromList([0xFF, 0xD8, 0xFF]));
    final second = (await profile())!;

    // Same path, different version: a different provider, a fresh URL.
    expect(second.avatarPath, first.avatarPath);
    expect(
      avatarUrlProvider((second.avatarPath!, second.updatedAt)),
      isNot(avatarUrlProvider((first.avatarPath!, first.updatedAt))),
    );
  });
}
