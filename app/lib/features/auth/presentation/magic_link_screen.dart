import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/app/routes.dart';
import 'package:rumbo/features/auth/data/auth_repository.dart';
import 'package:rumbo/features/auth/domain/auth_failure.dart';
import 'package:rumbo/features/auth/presentation/auth_validators.dart';
import 'package:rumbo/features/auth/presentation/widgets/auth_error_message.dart';
import 'package:rumbo/features/auth/presentation/widgets/auth_layout.dart';
import 'package:rumbo/features/auth/presentation/widgets/check_email_view.dart';
import 'package:rumbo/features/auth/presentation/widgets/submit_button.dart';

/// Sign-in without a password: asks for the email and sends a link to it.
class MagicLinkScreen extends ConsumerStatefulWidget {
  const MagicLinkScreen({this.from, this.initialEmail, super.key});

  /// Where the user was going before being sent to sign in, if anywhere.
  final String? from;

  /// The email already typed on the sign-in screen, if any.
  final String? initialEmail;

  @override
  ConsumerState<MagicLinkScreen> createState() => _MagicLinkScreenState();
}

class _MagicLinkScreenState extends ConsumerState<MagicLinkScreen> {
  final _formKey = GlobalKey<FormState>();
  // `late` runs the initializer on first use, when `widget` is available.
  late final _email = TextEditingController(text: widget.initialEmail);

  var _submitting = false;
  AuthFailure? _failure;
  var _autovalidate = AutovalidateMode.disabled;

  /// The address the link was sent to, once sent.
  String? _sentTo;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _send(String email) => ref
      .read(authRepositoryProvider)
      .sendMagicLink(email: email, from: widget.from);

  Future<void> _submit() async {
    setState(() {
      _autovalidate = AutovalidateMode.onUserInteraction;
      _failure = null;
    });
    if (!_formKey.currentState!.validate()) return;

    setState(() => _submitting = true);
    final email = _email.text.trim();
    try {
      await _send(email);
      if (mounted) setState(() => _sentTo = email);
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
      title: 'Entrar sin contraseña',
      child: switch (_sentTo) {
        // The same text whether the email has an account or not, so the
        // screen does not reveal which emails are registered.
        final email? => CheckEmailView(
          message:
              'Si $email tiene una cuenta en Rumbo, te hemos enviado un '
              'enlace para entrar. Ábrelo en este dispositivo.',
          onResend: () => _send(email),
          onBack: _goToLogin,
        ),
        null => _buildForm(),
      },
    );
  }

  Widget _buildForm() {
    return Form(
      key: _formKey,
      autovalidateMode: _autovalidate,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Te enviaremos un enlace por correo para entrar sin escribir tu '
            'contraseña.',
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _email,
            decoration: const InputDecoration(labelText: 'Correo electrónico'),
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            autocorrect: false,
            textInputAction: TextInputAction.done,
            onFieldSubmitted: (_) => _submit(),
            validator: validateEmail,
          ),
          if (_failure case final failure?) ...[
            const SizedBox(height: 16),
            AuthErrorMessage(failure),
          ],
          const SizedBox(height: 24),
          SubmitButton(
            label: 'Enviarme el enlace',
            submitting: _submitting,
            onPressed: _submit,
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: _goToLogin,
            child: const Text('Entrar con contraseña'),
          ),
        ],
      ),
    );
  }
}
