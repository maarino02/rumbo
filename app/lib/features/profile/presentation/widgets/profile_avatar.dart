import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/features/profile/domain/profile.dart';
import 'package:rumbo/features/profile/presentation/profile_provider.dart';

/// The round picture of a user: their photo or, without one (or while it
/// loads), the first letter of their name.
class ProfileAvatar extends ConsumerWidget {
  const ProfileAvatar({required this.profile, this.radius = 20, super.key});

  /// `null` while loading: shows a generic icon.
  final Profile? profile;
  final double radius;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = this.profile;
    final path = profile?.avatarPath;
    final url = profile == null || path == null
        ? null
        : ref.watch(avatarUrlProvider((path, profile.updatedAt))).value;

    if (url != null) {
      return CircleAvatar(
        radius: radius,
        backgroundImage: NetworkImage(url),
        // Without a handler, a failed download (offline, expired URL) is
        // reported as an error; the circle stays empty instead.
        onBackgroundImageError: (_, _) {},
      );
    }

    final name = profile?.displayName;
    return CircleAvatar(
      radius: radius,
      child: name == null
          ? Icon(Icons.person, size: radius)
          // characters (not the String itself) splits by what the user sees
          // as one character, so a name starting with an emoji keeps it whole.
          : Text(
              name.characters.first.toUpperCase(),
              style: TextStyle(fontSize: radius * 0.9),
            ),
    );
  }
}
