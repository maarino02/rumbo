import 'package:material_ui/material_ui.dart';

/// Asks the user to confirm an action that cannot be undone. Returns `true`
/// only if they tap [confirmLabel]; cancelling or closing the dialog is
/// `false`.
///
/// [dismissLabel] is for when "Cancelar" could be taken for the action itself.
Future<bool> confirmAction(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  String dismissLabel = 'Cancelar',
}) async {
  // showDialog completes with the value passed to Navigator.pop, or null
  // when the dialog is closed by tapping outside it.
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(dismissLabel),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, true),
          style: TextButton.styleFrom(
            foregroundColor: Theme.of(context).colorScheme.error,
          ),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}
