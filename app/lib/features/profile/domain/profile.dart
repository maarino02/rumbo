import 'package:flutter/foundation.dart';

/// The public data of a user: a row of `profiles`.
@immutable
class Profile {
  const Profile({
    required this.id,
    required this.displayName,
    required this.updatedAt,
    this.avatarPath,
  });

  /// Builds a profile from a row as PostgREST returns it (JSON with the
  /// column names). The casts fail loudly if the shape is not the expected
  /// one, instead of carrying a wrong value through the app.
  factory Profile.fromJson(Map<String, dynamic> json) => Profile(
    id: json['id'] as String,
    displayName: json['display_name'] as String,
    avatarPath: json['avatar_path'] as String?,
    updatedAt: DateTime.parse(json['updated_at'] as String),
  );

  final String id;
  final String displayName;

  /// Path of the photo in the `avatars` bucket, or `null` without a photo.
  final String? avatarPath;

  /// Changes with every update, so it also tells when the photo changed.
  final DateTime updatedAt;

  @override
  bool operator ==(Object other) =>
      other is Profile &&
      other.id == id &&
      other.displayName == displayName &&
      other.avatarPath == avatarPath &&
      other.updatedAt == updatedAt;

  @override
  int get hashCode => Object.hash(id, displayName, avatarPath, updatedAt);

  @override
  String toString() =>
      'Profile(id: $id, displayName: $displayName, avatarPath: $avatarPath, '
      'updatedAt: $updatedAt)';
}
