import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/features/profile/data/profile_repository.dart';
import 'package:rumbo/features/profile/domain/profile.dart';
import 'package:rumbo/features/profile/domain/profile_failure.dart';

final testProfile = Profile(
  id: 'user-1',
  displayName: 'Ana',
  updatedAt: DateTime.utc(2026, 12, 2),
);

/// An in-memory [ProfileRepository]: one profile per user id.
class FakeProfileRepository extends Fake implements ProfileRepository {
  FakeProfileRepository([Iterable<Profile>? profiles])
    : _profiles = {
        for (final p in profiles ?? [testProfile]) p.id: p,
      };

  final Map<String, Profile> _profiles;

  /// When set, the next call throws it.
  ProfileFailure? failure;

  /// When set, calls wait for it, to see the screens loading or saving.
  Completer<void>? pending;

  /// How many times each user's profile was read.
  final fetches = <String>[];

  @override
  Future<Profile> fetch(String userId) async {
    fetches.add(userId);
    await pending?.future;
    if (failure case final failure?) throw failure;
    return _profiles[userId] ?? (throw ProfileFailure.unknown);
  }

  @override
  Future<Profile> rename(String userId, String displayName) =>
      _change(userId, displayName: displayName.trim());

  /// The bytes of the last uploaded photo.
  Uint8List? uploaded;

  @override
  Future<Profile> uploadAvatar(String userId, Uint8List bytes) {
    uploaded = bytes;
    return _change(userId, avatarPath: ProfileRepository.avatarPathOf(userId));
  }

  @override
  Future<Profile> removeAvatar(String userId) =>
      _change(userId, removeAvatar: true);

  @override
  Future<String> avatarUrl(String path) async => 'https://example.com/$path';

  /// Like the database: every change gets a later updated_at.
  Future<Profile> _change(
    String userId, {
    String? displayName,
    String? avatarPath,
    bool removeAvatar = false,
  }) async {
    await pending?.future;
    if (failure case final failure?) throw failure;
    final current = _profiles[userId]!;
    return _profiles[userId] = Profile(
      id: userId,
      displayName: displayName ?? current.displayName,
      avatarPath: removeAvatar ? null : avatarPath ?? current.avatarPath,
      updatedAt: current.updatedAt.add(const Duration(minutes: 1)),
    );
  }
}
