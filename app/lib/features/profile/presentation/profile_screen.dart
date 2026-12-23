import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/app/routes.dart';
import 'package:rumbo/core/presentation/widgets/submit_button.dart';
import 'package:rumbo/features/auth/data/auth_repository.dart';
import 'package:rumbo/features/auth/presentation/auth_state_provider.dart';
import 'package:rumbo/features/auth/presentation/auth_validators.dart';
import 'package:rumbo/features/locations/presentation/sharing_notifier.dart';
import 'package:rumbo/features/notifications/presentation/notifications_notifier.dart';
import 'package:rumbo/features/notifications/presentation/notifications_switch.dart';
import 'package:rumbo/features/profile/domain/profile.dart';
import 'package:rumbo/features/profile/domain/profile_failure.dart';
import 'package:rumbo/features/profile/presentation/avatar_picker.dart';
import 'package:rumbo/features/profile/presentation/delete_account_dialog.dart';
import 'package:rumbo/features/profile/presentation/profile_failure_message.dart';
import 'package:rumbo/features/profile/presentation/profile_provider.dart';
import 'package:rumbo/features/profile/presentation/widgets/profile_avatar.dart';

/// The profile of the signed-in user: photo, name, sign-out and deleting the
/// account.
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
        // `hasValue: true` instead of `value?`: a null profile (signed out)
        // is data, not loading. The router leaves this screen right away.
        child: switch (profile) {
          AsyncValue(:final value, hasValue: true) =>
            value == null
                ? const SizedBox.shrink()
                : _ProfileContent(profile: value),
          AsyncValue(hasError: true) => _LoadError(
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
              _AvatarSection(profile: profile),
              if (email != null) ...[
                const SizedBox(height: 16),
                Text(email, textAlign: TextAlign.center),
              ],
              const SizedBox(height: 32),
              // The key gives a fresh form (and controller) for another
              // user's profile, instead of keeping the previous text.
              _NameForm(key: ValueKey(profile.id), profile: profile),
              const NotificationsSwitch(),
              const SizedBox(height: 32),
              OutlinedButton.icon(
                icon: const Icon(Icons.password),
                label: const Text('Cambiar contraseña'),
                // push: "back" returns to the profile.
                onPressed: () => context.push(AppRoutes.newPassword),
              ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                icon: const Icon(Icons.logout),
                label: const Text('Cerrar sesión'),
                onPressed: () => _signOut(ref),
              ),
              const SizedBox(height: 32),
              OutlinedButton.icon(
                icon: const Icon(Icons.delete_forever_outlined),
                label: const Text('Borrar cuenta'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Theme.of(context).colorScheme.error,
                ),
                onPressed: () => _deleteAccount(context, ref),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Signs out on this device. The router sends the user to sign-in when the
/// session ends.
Future<void> _signOut(WidgetRef ref) async {
  final auth = ref.read(authRepositoryProvider);
  // Both need the session, and neither depends on the other. Neither fails.
  await Future.wait([
    ref.read(sharingProvider.notifier).stopToSignOut(),
    ref.read(notificationsProvider.notifier).unregisterToSignOut(),
  ]);
  await auth.signOut();
}

/// Deletes the account once the dialog confirms it, and then signs out.
///
/// The position and the device are stopped after the deletion, not before:
/// if it fails, nothing has changed. Their rows are already gone with the
/// account; this stops reading the position and receiving notifications.
Future<void> _deleteAccount(BuildContext context, WidgetRef ref) async {
  final deleted = await showDialog<bool>(
    context: context,
    builder: (_) => const DeleteAccountDialog(),
  );
  if (deleted != true || !context.mounted) return;
  // The messenger of the whole app: the message stays on screen after the
  // router has gone to sign-in and this screen is gone.
  final messenger = ScaffoldMessenger.of(context);
  await _signOut(ref);
  messenger.showSnackBar(
    const SnackBar(content: Text('Tu cuenta se ha borrado')),
  );
}

/// The photo, with buttons to change or remove it.
class _AvatarSection extends ConsumerStatefulWidget {
  const _AvatarSection({required this.profile});

  final Profile profile;

  @override
  ConsumerState<_AvatarSection> createState() => _AvatarSectionState();
}

class _AvatarSectionState extends ConsumerState<_AvatarSection> {
  var _busy = false;
  ProfileFailure? _failure;

  Future<void> _change() async {
    final Uint8List? bytes;
    try {
      bytes = await ref.read(avatarPickerProvider)();
    } on Exception {
      // The gallery could not open (for example, access denied on iOS).
      setState(() => _failure = ProfileFailure.unknown);
      return;
    }
    // null: the user closed the gallery without choosing.
    if (bytes == null || !mounted) return;
    await _run(() => ref.read(profileProvider.notifier).setAvatar(bytes!));
  }

  Future<void> _remove() =>
      _run(() => ref.read(profileProvider.notifier).removeAvatar());

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _failure = null;
    });
    try {
      await action();
    } on ProfileFailure catch (failure) {
      if (mounted) setState(() => _failure = failure);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        // Stack: draws its children on top of each other, here the progress
        // indicator over the photo while it uploads.
        Stack(
          alignment: Alignment.center,
          children: [
            ProfileAvatar(profile: widget.profile, radius: 48),
            if (_busy) const CircularProgressIndicator(),
          ],
        ),
        const SizedBox(height: 8),
        // Wrap: like a Row, but moves buttons to a new line if they do not fit.
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          children: [
            TextButton.icon(
              icon: const Icon(Icons.photo_library_outlined),
              label: const Text('Cambiar foto'),
              onPressed: _busy ? null : _change,
            ),
            if (widget.profile.avatarPath != null)
              TextButton.icon(
                icon: const Icon(Icons.delete_outline),
                label: const Text('Quitar foto'),
                onPressed: _busy ? null : _remove,
              ),
          ],
        ),
        if (_failure case final failure?)
          Semantics(
            liveRegion: true,
            child: Text(
              profileFailureMessage(failure),
              textAlign: TextAlign.center,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
      ],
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
