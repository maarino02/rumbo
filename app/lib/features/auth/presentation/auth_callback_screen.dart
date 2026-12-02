import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/app/routes.dart';
import 'package:rumbo/features/auth/data/auth_repository.dart';
import 'package:rumbo/features/auth/presentation/auth_state_provider.dart';
import 'package:rumbo/features/auth/presentation/widgets/auth_error_message.dart';
import 'package:rumbo/features/auth/presentation/widgets/auth_layout.dart';

/// Where email links (sign-up confirmation, magic link) open the app.
///
/// Supabase exchanges the code in the URL for a session on its own; when the
/// session arrives, the router leaves this screen. Here there is only
/// something to show while waiting, or why the link did not work.
class AuthCallbackScreen extends ConsumerWidget {
  const AuthCallbackScreen({required this.uri, super.key});

  /// The URL the app was opened with, including its query.
  final Uri uri;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final exchangeFailure = ref.watch(authCallbackFailureProvider).value;
    final failure = AuthRepository.callbackUrlFailure(uri) ?? exchangeFailure;

    return AuthLayout(
      title: 'Iniciar sesión',
      child: failure == null
          ? const Column(
              children: [
                CircularProgressIndicator(),
                SizedBox(height: 16),
                Text('Entrando…'),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AuthErrorMessage(failure),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: () => context.go(AppRoutes.login),
                  child: const Text('Ir a iniciar sesión'),
                ),
              ],
            ),
    );
  }
}
