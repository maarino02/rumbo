import 'package:material_ui/material_ui.dart';
import 'package:rumbo/features/profile/domain/profile.dart';

/// The round picture of a user. For now, the first letter of the name; the
/// photo comes with the avatars bucket.
class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({required this.profile, this.radius = 20, super.key});

  /// `null` while loading: shows a generic icon.
  final Profile? profile;
  final double radius;

  @override
  Widget build(BuildContext context) {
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
