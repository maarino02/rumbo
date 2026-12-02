import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/app/routes.dart';

/// Sign-up screen. Placeholder until the form is added.
class RegisterScreen extends StatelessWidget {
  const RegisterScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Crear una cuenta')),
      body: Center(
        child: TextButton(
          onPressed: () => context.go(AppRoutes.login),
          child: const Text('Ya tengo cuenta'),
        ),
      ),
    );
  }
}
