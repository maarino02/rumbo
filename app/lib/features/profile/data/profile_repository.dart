import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rumbo/core/data/supabase_client_provider.dart';
import 'package:rumbo/features/profile/domain/profile.dart';
import 'package:rumbo/features/profile/domain/profile_failure.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final profileRepositoryProvider = Provider<ProfileRepository>(
  (ref) => ProfileRepository(ref.watch(supabaseClientProvider)),
);

/// Reads and changes rows of `profiles`.
///
/// Row-Level Security decides what each user can do: for now, read and
/// update only their own row, and only `display_name` and `avatar_path`.
class ProfileRepository {
  ProfileRepository(this._client);

  final SupabaseClient _client;

  /// Every column the app uses, listed so a new column is not sent to the
  /// app by accident.
  static const _columns = 'id, display_name, avatar_path, updated_at';

  Future<Profile> fetch(String userId) => _guard(() async {
    final row = await _client
        .from('profiles')
        .select(_columns)
        .eq('id', userId)
        .single();
    return Profile.fromJson(row);
  });

  /// Changes the name and returns the updated profile.
  Future<Profile> rename(String userId, String displayName) => _guard(() async {
    final row = await _client
        .from('profiles')
        .update({'display_name': displayName.trim()})
        .eq('id', userId)
        // Returns the row as it is after the update, with the new updated_at.
        .select(_columns)
        .single();
    return Profile.fromJson(row);
  });

  Future<T> _guard<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on PostgrestException catch (error, stackTrace) {
      Error.throwWithStackTrace(_toFailure(error), stackTrace);
    } on Exception catch (_, stackTrace) {
      // Anything else comes from the HTTP request itself: no connection,
      // DNS, timeout...
      Error.throwWithStackTrace(ProfileFailure.network, stackTrace);
    }
  }

  static ProfileFailure _toFailure(PostgrestException error) =>
      switch (error.code) {
        // check_violation: the database rejected the name.
        '23514' => ProfileFailure.invalidName,
        _ => ProfileFailure.unknown,
      };
}
