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

  /// Changes the name. Throws a `ProfileFailure` if it cannot, and then the
  /// state keeps the previous profile.
  Future<void> rename(String displayName) async {
    final current = state.value;
    if (current == null) return;
    final updated = await ref
        .read(profileRepositoryProvider)
        .rename(current.id, displayName);
    // The notifier may have been disposed while waiting (for example, after
    // a sign-out); then there is no state to set.
    if (ref.mounted) state = AsyncData(updated);
  }
}
