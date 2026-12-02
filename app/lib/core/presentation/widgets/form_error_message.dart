import 'package:material_ui/material_ui.dart';

/// The error of the last attempt to send a form, shown near the submit button
/// until the next attempt.
class FormErrorMessage extends StatelessWidget {
  const FormErrorMessage(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    // A live region: screen readers announce the text when it appears.
    return Semantics(
      liveRegion: true,
      child: Text(message, style: TextStyle(color: colors.error)),
    );
  }
}
