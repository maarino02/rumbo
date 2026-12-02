import 'package:material_ui/material_ui.dart';
import 'package:rumbo/features/auth/domain/auth_failure.dart';
import 'package:rumbo/features/auth/presentation/auth_failure_message.dart';

/// The error of the last attempt, shown above the submit button until the
/// next one.
class AuthErrorMessage extends StatelessWidget {
  const AuthErrorMessage(this.failure, {super.key});

  final AuthFailure failure;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    // A live region: screen readers announce the text when it appears.
    return Semantics(
      liveRegion: true,
      child: Text(
        authFailureMessage(failure),
        style: TextStyle(color: colors.error),
      ),
    );
  }
}
