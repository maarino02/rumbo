import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/features/auth/data/auth_repository.dart';
import 'package:rumbo/features/auth/presentation/auth_state_provider.dart';
import 'package:rumbo/features/auth/presentation/auth_validators.dart';
import 'package:rumbo/features/auth/presentation/widgets/submit_button.dart';
import 'package:rumbo/features/profile/domain/profile.dart';
import 'package:rumbo/features/profile/domain/profile_failure.dart';
import 'package:rumbo/features/profile/presentation/profile_failure_message.dart';
import 'package:rumbo/features/profile/presentation/profile_provider.dart';
import 'package:rumbo/features/profile/presentation/widgets/profile_avatar.dart';

/// The profile of the signed-in user: photo, name and sign-out.
class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(profileProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Tu perfil')),
      body: SafeArea(
        // `switch` on the AsyncValue: one branch per state, checked by the
        // compiler. Data that was already loaded wins over a later reload.
        child: switch (profile) {
          AsyncValue(:final value?) => _ProfileContent(profile: value),
          AsyncError() => _LoadError(
            onRetry: () => ref.invalidate(profileProvider),
          ),
          _ => const Center(child: CircularProgressIndicator()),
        },
      ),
    );
  }
}

class _ProfileContent extends ConsumerWidget {
  const _ProfileContent({required this.profile});

  final Profile profile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final email = ref.watch(currentUserProvider)?.email;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(child: ProfileAvatar(profile: profile, radius: 48)),
              if (email != null) ...[
                const SizedBox(height: 16),
                Text(email, textAlign: TextAlign.center),
              ],
              const SizedBox(height: 32),
              // The key gives a fresh form (and controller) for another
              // user's profile, instead of keeping the previous text.
              _NameForm(key: ValueKey(profile.id), profile: profile),
              const SizedBox(height: 32),
              OutlinedButton.icon(
                icon: const Icon(Icons.logout),
                label: const Text('Cerrar sesión'),
                // The router sends the user to sign-in when the session ends.
                onPressed: () => ref.read(authRepositoryProvider).signOut(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NameForm extends ConsumerStatefulWidget {
  const _NameForm({required this.profile, super.key});

  final Profile profile;

  @override
  ConsumerState<_NameForm> createState() => _NameFormState();
}

class _NameFormState extends ConsumerState<_NameForm> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.profile.displayName);

  var _saving = false;
  ProfileFailure? _failure;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _failure = null);
    if (!_formKey.currentState!.validate()) return;
    // Nothing to send if the name did not change.
    if (_name.text.trim() == widget.profile.displayName) return;

    setState(() => _saving = true);
    try {
      await ref.read(profileProvider.notifier).rename(_name.text);
      if (!mounted) return;
      // The saved name, trimmed by the repository.
      _name.text = _name.text.trim();
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Nombre guardado')));
    } on ProfileFailure catch (failure) {
      if (mounted) setState(() => _failure = failure);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      key: _formKey,
      autovalidateMode: AutovalidateMode.onUserInteraction,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextFormField(
            controller: _name,
            decoration: const InputDecoration(
              labelText: 'Nombre',
              helperText: 'Así te verán tus amigos',
            ),
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.done,
            onFieldSubmitted: (_) => _save(),
            validator: validateDisplayName,
          ),
          if (_failure case final failure?) ...[
            const SizedBox(height: 16),
            Semantics(
              liveRegion: true,
              child: Text(
                profileFailureMessage(failure),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          ],
          const SizedBox(height: 16),
          SubmitButton(
            label: 'Guardar nombre',
            submitting: _saving,
            onPressed: _save,
          ),
        ],
      ),
    );
  }
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('No hemos podido cargar tu perfil.'),
          const SizedBox(height: 16),
          FilledButton(onPressed: onRetry, child: const Text('Reintentar')),
        ],
      ),
    );
  }
}
