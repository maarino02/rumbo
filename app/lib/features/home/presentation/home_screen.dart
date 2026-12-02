import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/app/routes.dart';
import 'package:rumbo/features/events/presentation/my_events_list.dart';
import 'package:rumbo/features/profile/presentation/profile_provider.dart';
import 'package:rumbo/features/profile/presentation/widgets/profile_avatar.dart';

/// First screen of the app: the user's events, the button to create one and
/// the button to the profile.
///
/// It is the frame of the screen; each feature brings its own content (the
/// list comes from `events`).
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // `.value` is null while loading or after an error: the avatar shows a
    // generic icon until the profile arrives.
    final profile = ref.watch(profileProvider).value;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Mis quedadas'),
        actions: [
          IconButton(
            tooltip: 'Tu perfil',
            icon: ProfileAvatar(profile: profile, radius: 16),
            onPressed: () => context.go(AppRoutes.profile),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: const SafeArea(child: MyEventsList()),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.go(AppRoutes.newEvent),
        icon: const Icon(Icons.add),
        label: const Text('Nueva quedada'),
      ),
    );
  }
}
