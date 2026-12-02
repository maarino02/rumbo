import 'package:material_ui/material_ui.dart';

/// The main button of a form. While [submitting], it is disabled and shows a
/// progress indicator, so the form cannot be sent twice.
class SubmitButton extends StatelessWidget {
  const SubmitButton({
    required this.label,
    required this.submitting,
    required this.onPressed,
    super.key,
  });

  final String label;
  final bool submitting;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return FilledButton(
      // A null onPressed disables the button.
      onPressed: submitting ? null : onPressed,
      child: submitting
          ? const SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Text(label),
    );
  }
}
