import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/app/routes.dart';

/// Sign-in screen. Placeholder until the form is added.
class LoginScreen extends StatelessWidget {
  const LoginScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Iniciar sesión')),
      body: Center(
        child: TextButton(
          onPressed: () => context.go(AppRoutes.register),
          child: const Text('Crear una cuenta'),
        ),
      ),
    );
  }
}
