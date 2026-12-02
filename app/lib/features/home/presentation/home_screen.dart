import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/app/routes.dart';
import 'package:rumbo/features/profile/presentation/profile_provider.dart';
import 'package:rumbo/features/profile/presentation/widgets/profile_avatar.dart';

/// First screen of the app. For now it only shows the app name and the
/// button to the profile.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // `.value` is null while loading or after an error: the avatar shows a
    // generic icon until the profile arrives.
    final profile = ref.watch(profileProvider).value;
    return Scaffold(
      appBar: AppBar(
        actions: [
          IconButton(
            tooltip: 'Tu perfil',
            icon: ProfileAvatar(profile: profile, radius: 16),
            onPressed: () => context.go(AppRoutes.profile),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Center(
        child: Text('Rumbo', style: Theme.of(context).textTheme.displayMedium),
      ),
    );
  }
}
