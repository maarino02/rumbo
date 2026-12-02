import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/features/profile/domain/profile.dart';

void main() {
  test('reads a row as PostgREST returns it', () {
    final profile = Profile.fromJson(const {
      'id': 'user-1',
      'display_name': 'Ana',
      'avatar_path': null,
      'updated_at': '2026-12-02T10:00:00.123456+00:00',
    });

    expect(
      profile,
      Profile(
        id: 'user-1',
        displayName: 'Ana',
        updatedAt: DateTime.utc(2026, 12, 2, 10, 0, 0, 123, 456),
      ),
    );
    expect(profile.updatedAt.isUtc, isTrue);
  });

  test('fails on a row with an unexpected shape', () {
    expect(
      () => Profile.fromJson(const {'id': 'user-1', 'display_name': 42}),
      throwsA(isA<TypeError>()),
    );
  });
}
