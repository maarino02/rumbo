import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/features/auth/data/auth_repository.dart';

/// First screen of the app. For now it only shows the app name and the
/// sign-out button.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(
        actions: [
          IconButton(
            icon: const Icon(Icons.logout),
            tooltip: 'Cerrar sesión',
            // No navigation: the router sends the user to sign-in when the
            // session ends.
            onPressed: () => ref.read(authRepositoryProvider).signOut(),
          ),
        ],
      ),
      body: Center(
        child: Text('Rumbo', style: Theme.of(context).textTheme.displayMedium),
      ),
    );
  }
}
