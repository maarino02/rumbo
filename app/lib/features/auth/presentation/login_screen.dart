import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/app/routes.dart';
import 'package:rumbo/core/config/web_url_provider.dart';
import 'package:rumbo/core/presentation/link_launcher.dart';
import 'package:rumbo/core/presentation/widgets/submit_button.dart';
import 'package:rumbo/features/auth/data/auth_repository.dart';
import 'package:rumbo/features/auth/domain/auth_failure.dart';
import 'package:rumbo/features/auth/presentation/auth_validators.dart';
import 'package:rumbo/features/auth/presentation/widgets/auth_error_message.dart';
import 'package:rumbo/features/auth/presentation/widgets/auth_layout.dart';
import 'package:rumbo/features/auth/presentation/widgets/password_field.dart';

/// Sign-in with email and password.
///
/// After a successful sign-in there is no navigation here: the session
/// changes and the router redirects to [from] or home.
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({this.from, super.key});

  /// Where the user was going before being sent here, if anywhere.
  final String? from;

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  // Gives access to the Form from outside its build, to validate it.
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();

  var _submitting = false;
  AuthFailure? _failure;
  // No errors under the fields until the first attempt to submit.
  var _autovalidate = AutovalidateMode.disabled;

  @override
  void dispose() {
    // Controllers hold resources and must be released with the widget.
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
      await ref
          .read(authRepositoryProvider)
          .signIn(email: _email.text, password: _password.text);
    } on AuthFailure catch (failure) {
      // `mounted` is false if the screen was closed while waiting.
      if (mounted) setState(() => _failure = failure);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AuthLayout(
      title: 'Iniciar sesión',
      child: Form(
        key: _formKey,
        autovalidateMode: _autovalidate,
        // Groups the fields for password managers. When the screen closes
        // after signing in, it asks them to save the credentials.
        child: AutofillGroup(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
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
                autofillHints: const [AutofillHints.password],
                validator: validatePassword,
                onSubmitted: _submit,
              ),
              if (_failure case final failure?) ...[
                const SizedBox(height: 16),
                AuthErrorMessage(failure),
              ],
              const SizedBox(height: 24),
              SubmitButton(
                label: 'Entrar',
                submitting: _submitting,
                onPressed: _submit,
              ),
              const SizedBox(height: 8),
              TextButton(
                // The typed email goes as `extra`: kept in memory for the
                // next screen, never in the URL (or the browser history).
                onPressed: () => context.go(
                  AppRoutes.withFrom(AppRoutes.magicLink, widget.from),
                  extra: _email.text.trim(),
                ),
                child: const Text('Entrar con un enlace por correo'),
              ),
              TextButton(
                onPressed: () => context.go(
                  AppRoutes.forgotPassword,
                  extra: _email.text.trim(),
                ),
                child: const Text('¿Has olvidado tu contraseña?'),
              ),
              TextButton(
                onPressed: () => context.go(
                  AppRoutes.withFrom(AppRoutes.register, widget.from),
                ),
                child: const Text('¿No tienes cuenta? Crea una'),
              ),
              if (ref.watch(aboutUrlProvider) case final url?)
                TextButton(
                  onPressed: () => ref.read(linkLauncherProvider)(url),
                  child: const Text('¿Qué es Rumbo?'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
