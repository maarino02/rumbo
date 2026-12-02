import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/app/routes.dart';
import 'package:rumbo/features/auth/data/auth_repository.dart';
import 'package:rumbo/features/auth/domain/auth_failure.dart';
import 'package:rumbo/features/auth/domain/sign_up_result.dart';
import 'package:rumbo/features/auth/presentation/auth_validators.dart';
import 'package:rumbo/features/auth/presentation/widgets/auth_error_message.dart';
import 'package:rumbo/features/auth/presentation/widgets/auth_layout.dart';
import 'package:rumbo/features/auth/presentation/widgets/password_field.dart';
import 'package:rumbo/features/auth/presentation/widgets/submit_button.dart';

/// Sign-up with name, email and password.
///
/// With email confirmation enabled, the form is replaced by a message asking
/// the user to open the email. Without it, the session starts and the router
/// redirects.
class RegisterScreen extends ConsumerStatefulWidget {
  const RegisterScreen({this.from, super.key});

  /// Where the user was going before being sent to sign in, if anywhere.
  final String? from;

  @override
  ConsumerState<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends ConsumerState<RegisterScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();

  var _submitting = false;
  AuthFailure? _failure;
  var _autovalidate = AutovalidateMode.disabled;

  /// The address the confirmation email was sent to, once signed up.
  String? _sentTo;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _autovalidate = AutovalidateMode.onUserInteraction;
      _failure = null;
    });
    if (!_formKey.currentState!.validate()) return;

    setState(() => _submitting = true);
    try {
      final result = await ref
          .read(authRepositoryProvider)
          .signUp(
            email: _email.text,
            password: _password.text,
            displayName: _name.text,
          );
      if (mounted && result == SignUpResult.confirmationRequired) {
        setState(() => _sentTo = _email.text.trim());
      }
    } on AuthFailure catch (failure) {
      if (mounted) setState(() => _failure = failure);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  void _goToLogin() =>
      context.go(AppRoutes.withFrom(AppRoutes.login, widget.from));

  @override
  Widget build(BuildContext context) {
    return AuthLayout(
      title: 'Crear una cuenta',
      child: switch (_sentTo) {
        final email? => _CheckEmail(email: email, onContinue: _goToLogin),
        null => _buildForm(),
      },
    );
  }

  Widget _buildForm() {
    return Form(
      key: _formKey,
      autovalidateMode: _autovalidate,
      child: AutofillGroup(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextFormField(
              controller: _name,
              decoration: const InputDecoration(
                labelText: 'Nombre',
                helperText: 'Así te verán tus amigos',
              ),
              autofillHints: const [AutofillHints.name],
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
              validator: validateDisplayName,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _email,
              decoration: const InputDecoration(
                labelText: 'Correo electrónico',
              ),
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              autocorrect: false,
              textInputAction: TextInputAction.next,
              validator: validateEmail,
            ),
            const SizedBox(height: 16),
            PasswordField(
              controller: _password,
              autofillHints: const [AutofillHints.newPassword],
              validator: validateNewPassword,
              onSubmitted: _submit,
            ),
            if (_failure case final failure?) ...[
              const SizedBox(height: 16),
              AuthErrorMessage(failure),
            ],
            const SizedBox(height: 24),
            SubmitButton(
              label: 'Crear cuenta',
              submitting: _submitting,
              onPressed: _submit,
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: _goToLogin,
              child: const Text('¿Ya tienes cuenta? Inicia sesión'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Shown after signing up while the email is not confirmed.
///
/// Also shown when the email already had an account: Supabase does not say
/// so, to avoid revealing which emails are registered.
class _CheckEmail extends StatelessWidget {
  const _CheckEmail({required this.email, required this.onContinue});

  final String email;
  final VoidCallback onContinue;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Icon(Icons.mark_email_read_outlined, size: 64),
        const SizedBox(height: 16),
        Text(
          'Revisa tu correo',
          style: textTheme.headlineSmall,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 8),
        Text(
          'Te hemos enviado un enlace a $email. Ábrelo en este dispositivo '
          'para confirmar tu cuenta y entrar. Si no lo ves, mira en la '
          'carpeta de spam.',
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 24),
        FilledButton(
          onPressed: onContinue,
          child: const Text('Ir a iniciar sesión'),
        ),
      ],
    );
  }
}
