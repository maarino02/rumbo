import 'dart:async';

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
  Future<Profile> rename(String userId, String displayName) async {
    await pending?.future;
    if (failure case final failure?) throw failure;
    final current = _profiles[userId]!;
    return _profiles[userId] = Profile(
      id: userId,
      displayName: displayName.trim(),
      avatarPath: current.avatarPath,
      updatedAt: current.updatedAt.add(const Duration(minutes: 1)),
    );
  }
}
