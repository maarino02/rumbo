import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/features/auth/data/auth_repository.dart';
import 'package:rumbo/features/auth/domain/auth_failure.dart';
import 'package:rumbo/features/auth/presentation/auth_failure_message.dart';

/// Explains what deleting the account does, asks to type [confirmationWord]
/// and deletes it (ADR-0011). Completes with `true` once the account is
/// deleted; the caller then signs out.
///
/// The deletion runs here, so that a failure is shown next to the button and
/// the user can try again without typing the word again.
class DeleteAccountDialog extends ConsumerStatefulWidget {
  const DeleteAccountDialog({super.key});

  /// What the user types to confirm, in any case: it cannot be undone, so a
  /// single tap by mistake must not delete the account.
  static const confirmationWord = 'BORRAR';

  @override
  ConsumerState<DeleteAccountDialog> createState() =>
      _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends ConsumerState<DeleteAccountDialog> {
  final _word = TextEditingController();
  var _deleting = false;
  AuthFailure? _failure;

  bool get _confirmed =>
      _word.text.trim().toUpperCase() == DeleteAccountDialog.confirmationWord;

  @override
  void dispose() {
    _word.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    setState(() {
      _deleting = true;
      _failure = null;
    });
    try {
      await ref.read(authRepositoryProvider).deleteAccount();
      if (mounted) Navigator.pop(context, true);
    } on AuthFailure catch (failure) {
      // Nothing changed: the account is still there.
      if (mounted) {
        setState(() {
          _failure = failure;
          _deleting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    // PopScope: while deleting, neither "back" nor a tap outside closes the
    // dialog, so the answer of the function is never lost.
    return PopScope(
      canPop: !_deleting,
      child: AlertDialog(
        title: const Text('¿Borrar tu cuenta?'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Se borrarán tu perfil, tu foto, tus mensajes, tus votos y tu '
                'ubicación. No se puede deshacer.',
              ),
              const SizedBox(height: 12),
              const Text(
                'Las quedadas que organizas pasarán a quien lleve más tiempo '
                'en cada una. Las que no tienen a nadie más se borrarán.',
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _word,
                enabled: !_deleting,
                decoration: const InputDecoration(
                  labelText:
                      'Escribe ${DeleteAccountDialog.confirmationWord} para '
                      'confirmar',
                ),
                autocorrect: false,
                textCapitalization: TextCapitalization.characters,
                // Rebuilds to enable or disable the button as the user types.
                onChanged: (_) => setState(() {}),
              ),
              if (_failure case final failure?) ...[
                const SizedBox(height: 16),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    authFailureMessage(failure),
                    style: TextStyle(color: colors.error),
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _deleting ? null : () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: colors.error,
              foregroundColor: colors.onError,
            ),
            onPressed: _confirmed && !_deleting ? _delete : null,
            child: _deleting
                ? const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Borrar cuenta'),
          ),
        ],
      ),
    );
  }
}
