import 'package:material_ui/material_ui.dart';
import 'package:rumbo/features/auth/domain/auth_failure.dart';
import 'package:rumbo/features/auth/presentation/widgets/auth_error_message.dart';

/// "Check your email", after asking for a confirmation or sign-in link, with
/// a button to send it again.
class CheckEmailView extends StatefulWidget {
  const CheckEmailView({
    required this.message,
    required this.onResend,
    required this.onBack,
    super.key,
  });

  /// What was sent and what to do with it.
  final String message;

  /// Sends the email again; throws an [AuthFailure] if it cannot.
  final Future<void> Function() onResend;

  /// Goes back to the sign-in screen.
  final VoidCallback onBack;

  @override
  State<CheckEmailView> createState() => _CheckEmailViewState();
}

class _CheckEmailViewState extends State<CheckEmailView> {
  var _resending = false;
  var _resent = false;
  AuthFailure? _failure;

  Future<void> _resend() async {
    setState(() {
      _resending = true;
      _resent = false;
      _failure = null;
    });
    try {
      await widget.onResend();
      if (mounted) setState(() => _resent = true);
    } on AuthFailure catch (failure) {
      if (mounted) setState(() => _failure = failure);
    } finally {
      if (mounted) setState(() => _resending = false);
    }
  }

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
          '${widget.message} Si no lo ves, mira en la carpeta de spam.',
          textAlign: TextAlign.center,
        ),
        if (_resent) ...[
          const SizedBox(height: 16),
          Semantics(
            liveRegion: true,
            child: const Text(
              'Te lo hemos vuelto a enviar.',
              textAlign: TextAlign.center,
            ),
          ),
        ],
        if (_failure case final failure?) ...[
          const SizedBox(height: 16),
          AuthErrorMessage(failure),
        ],
        const SizedBox(height: 24),
        FilledButton(
          onPressed: widget.onBack,
          child: const Text('Ir a iniciar sesión'),
        ),
        const SizedBox(height: 8),
        TextButton(
          onPressed: _resending ? null : _resend,
          child: const Text('Volver a enviar'),
        ),
      ],
    );
  }
}
