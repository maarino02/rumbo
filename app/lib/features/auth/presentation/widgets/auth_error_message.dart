import 'package:material_ui/material_ui.dart';
import 'package:rumbo/core/presentation/widgets/form_error_message.dart';
import 'package:rumbo/features/auth/domain/auth_failure.dart';
import 'package:rumbo/features/auth/presentation/auth_failure_message.dart';

/// The error of the last sign-in or sign-up attempt, in Spanish.
class AuthErrorMessage extends StatelessWidget {
  const AuthErrorMessage(this.failure, {super.key});

  final AuthFailure failure;

  @override
  Widget build(BuildContext context) =>
      FormErrorMessage(authFailureMessage(failure));
}
