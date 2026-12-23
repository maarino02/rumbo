import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/app/routes.dart';
import 'package:rumbo/core/presentation/widgets/submit_button.dart';
import 'package:rumbo/features/auth/data/auth_repository.dart';
import 'package:rumbo/features/auth/domain/auth_failure.dart';
import 'package:rumbo/features/auth/presentation/auth_validators.dart';
import 'package:rumbo/features/auth/presentation/widgets/auth_error_message.dart';
import 'package:rumbo/features/auth/presentation/widgets/password_field.dart';

/// Choose a new password, with a session: opened from the profile, or by the
/// link of "forgot your password", which signs in first.
///
/// It does not ask for the current one: whoever signed in with a magic link
/// may not know it, and the session already gives full access to the account.
class NewPasswordScreen extends ConsumerStatefulWidget {
  const NewPasswordScreen({super.key});

  @override
  ConsumerState<NewPasswordScreen> createState() => _NewPasswordScreenState();
}

class _NewPasswordScreenState extends ConsumerState<NewPasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  final _password = TextEditingController();
  final _repeated = TextEditingController();

  var _submitting = false;
  AuthFailure? _failure;
  var _autovalidate = AutovalidateMode.disabled;

  @override
  void dispose() {
    _password.dispose();
    _repeated.dispose();
    super.dispose();
  }

  String? _validateRepeated(String? value) =>
      value == _password.text ? null : 'Las contraseñas no coinciden';

  Future<void> _submit() async {
    setState(() {
      _autovalidate = AutovalidateMode.onUserInteraction;
      _failure = null;
    });
    if (!_formKey.currentState!.validate()) return;

    setState(() => _submitting = true);
    try {
      await ref.read(authRepositoryProvider).updatePassword(_password.text);
    } on AuthFailure catch (failure) {
      if (mounted) {
        setState(() {
          _failure = failure;
          _submitting = false;
        });
      }
      return;
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Contraseña cambiada. Hemos cerrado la sesión en tus otros '
          'dispositivos.',
        ),
      ),
    );
    context.go(AppRoutes.home);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Cambiar contraseña')),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              // Tells password managers to save the new password.
              child: AutofillGroup(
                child: Form(
                  key: _formKey,
                  autovalidateMode: _autovalidate,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      PasswordField(
                        controller: _password,
                        label: 'Contraseña nueva',
                        autofillHints: const [AutofillHints.newPassword],
                        validator: validateNewPassword,
                      ),
                      const SizedBox(height: 16),
                      PasswordField(
                        controller: _repeated,
                        label: 'Repite la contraseña',
                        autofillHints: const [AutofillHints.newPassword],
                        validator: _validateRepeated,
                        onSubmitted: _submit,
                      ),
                      if (_failure case final failure?) ...[
                        const SizedBox(height: 16),
                        AuthErrorMessage(failure),
                      ],
                      const SizedBox(height: 24),
                      SubmitButton(
                        label: 'Guardar contraseña',
                        submitting: _submitting,
                        onPressed: _submit,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
