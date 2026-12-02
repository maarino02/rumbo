import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rumbo/features/auth/presentation/auth_state_provider.dart';
import 'package:rumbo/features/profile/data/profile_repository.dart';
import 'package:rumbo/features/profile/domain/profile.dart';

/// The profile of the signed-in user, or `null` when nobody is signed in.
final profileProvider = AsyncNotifierProvider<ProfileNotifier, Profile?>(
  ProfileNotifier.new,
);

/// Holds the profile and the operations that change it.
///
/// An AsyncNotifier is a provider with methods: [build] computes the initial
/// state (an AsyncValue: loading, error or data), and the methods replace it,
/// so every screen that watches the provider is redrawn with the new data.
class ProfileNotifier extends AsyncNotifier<Profile?> {
  @override
  Future<Profile?> build() async {
    // Watching the user runs build again on every sign-in and sign-out, so
    // the profile of the previous user is never shown to the next one.
    final user = ref.watch(currentUserProvider);
    if (user == null) return null;
    return ref.watch(profileRepositoryProvider).fetch(user.id);
  }

  /// Changes the name. Throws a `ProfileFailure` if it cannot.
  Future<void> rename(String displayName) =>
      _update((repository, userId) => repository.rename(userId, displayName));

  /// Uploads a new photo. Throws a `ProfileFailure` if it cannot.
  Future<void> setAvatar(Uint8List bytes) =>
      _update((repository, userId) => repository.uploadAvatar(userId, bytes));

  /// Removes the photo. Throws a `ProfileFailure` if it cannot.
  Future<void> removeAvatar() =>
      _update((repository, userId) => repository.removeAvatar(userId));

  /// Runs a change on the current user's profile and replaces the state with
  /// the result. If the change fails, the error goes to the caller (the
  /// screen shows it) and the state keeps the previous profile.
  Future<void> _update(
    Future<Profile> Function(ProfileRepository repository, String userId)
    change,
  ) async {
    final current = state.value;
    if (current == null) return;
    final updated = await change(
      ref.read(profileRepositoryProvider),
      current.id,
    );
    // The notifier may have been disposed while waiting (for example, after
    // a sign-out); then there is no state to set.
    if (ref.mounted) state = AsyncData(updated);
  }
}

/// A temporary URL to show a photo of the private `avatars` bucket.
///
/// A family: one provider per key, created on demand and cached while the
/// app runs. The key includes when the profile last changed: a new photo has
/// the same path, so without it the old URL (and the old image, cached by
/// URL) would still be shown.
final avatarUrlProvider = FutureProvider.family<String, (String, DateTime)>((
  ref,
  key,
) {
  // A record, destructured like a Python tuple: (path, version).
  final (path, _) = key;
  return ref.watch(profileRepositoryProvider).avatarUrl(path);
});
