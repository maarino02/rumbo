import 'package:material_ui/material_ui.dart';

/// A password text field with a button to show or hide what is typed.
///
/// A StatefulWidget because whether the text is visible belongs to this field
/// alone and must survive each rebuild of the form.
class PasswordField extends StatefulWidget {
  const PasswordField({
    required this.controller,
    required this.autofillHints,
    required this.validator,
    this.label = 'Contraseña',
    this.onSubmitted,
    super.key,
  });

  final TextEditingController controller;

  /// [AutofillHints.password] to sign in, [AutofillHints.newPassword] to sign
  /// up: password managers fill in the first and offer to generate the second.
  final List<String> autofillHints;
  final FormFieldValidator<String> validator;
  final String label;
  final VoidCallback? onSubmitted;

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  var _obscured = true;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: widget.controller,
      obscureText: _obscured,
      autofillHints: widget.autofillHints,
      validator: widget.validator,
      autocorrect: false,
      enableSuggestions: false,
      textInputAction: TextInputAction.done,
      onFieldSubmitted: (_) => widget.onSubmitted?.call(),
      decoration: InputDecoration(
        labelText: widget.label,
        suffixIcon: IconButton(
          icon: Icon(_obscured ? Icons.visibility : Icons.visibility_off),
          tooltip: _obscured ? 'Mostrar contraseña' : 'Ocultar contraseña',
          // setState tells Flutter that the state changed and build must run
          // again, like calling the setter of useState in React.
          onPressed: () => setState(() => _obscured = !_obscured),
        ),
      ),
    );
  }
}
