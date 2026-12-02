import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rumbo/core/data/supabase_client_provider.dart';
import 'package:rumbo/features/profile/domain/avatar_image.dart';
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

  /// Uploads [bytes] as the user's photo (replacing the previous one) and
  /// points the profile to it.
  Future<Profile> uploadAvatar(String userId, Uint8List bytes) =>
      _guard(() async {
        // Checked here too, so a wrong file fails with a clear reason before
        // using the network. The bucket applies the same limits.
        final contentType = avatarContentType(bytes);
        if (contentType == null) throw ProfileFailure.unsupportedImage;
        if (bytes.length > maxAvatarBytes) throw ProfileFailure.imageTooLarge;

        final path = avatarPathOf(userId);
        await _client.storage
            .from(_bucket)
            .uploadBinary(
              path,
              bytes,
              // upsert: replace the photo, the path is always the same.
              fileOptions: FileOptions(upsert: true, contentType: contentType),
            );
        // The new updated_at also tells the app to fetch a new URL.
        return _setAvatarPath(userId, path);
      });

  /// Removes the photo: first from the profile, then the file.
  ///
  /// In this order, a failure never leaves the profile pointing to a missing
  /// file. If deleting the file fails, the profile is already right and the
  /// next upload overwrites the file, so that error is not reported.
  Future<Profile> removeAvatar(String userId) => _guard(() async {
    final profile = await _setAvatarPath(userId, null);
    try {
      await _client.storage.from(_bucket).remove([avatarPathOf(userId)]);
    } on Exception {
      // Only cleanup failed; see above.
    }
    return profile;
  });

  /// A temporary URL to download a photo of the private bucket.
  Future<String> avatarUrl(String path) => _guard(
    () => _client.storage
        .from(_bucket)
        .createSignedUrl(path, _signedUrlLifetime.inSeconds),
  );

  /// The only path a user's photo can have: the storage policies and the
  /// `avatar_path` check of `profiles` allow nothing else.
  static String avatarPathOf(String userId) => '$userId/avatar';

  static const _bucket = 'avatars';

  /// Long enough to last a session of the app: the URL is cached while the
  /// app runs, and a new photo gets a new one.
  static const _signedUrlLifetime = Duration(days: 1);

  Future<Profile> _setAvatarPath(String userId, String? path) async {
    final row = await _client
        .from('profiles')
        .update({'avatar_path': path})
        .eq('id', userId)
        .select(_columns)
        .single();
    return Profile.fromJson(row);
  }

  Future<T> _guard<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on ProfileFailure {
      // Already translated (for example, by the checks before uploading).
      rethrow;
    } on PostgrestException catch (error, stackTrace) {
      Error.throwWithStackTrace(_toFailure(error), stackTrace);
    } on StorageException catch (error, stackTrace) {
      Error.throwWithStackTrace(_toStorageFailure(error), stackTrace);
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

  static ProfileFailure _toStorageFailure(StorageException error) =>
      switch (error.statusCode) {
        '413' => ProfileFailure.imageTooLarge,
        '415' => ProfileFailure.unsupportedImage,
        _ => ProfileFailure.unknown,
      };
}
