import 'package:material_ui/material_ui.dart';

/// Common frame of the sign-in and sign-up screens: a title bar and the
/// content centered, scrollable (for small phones with the keyboard open)
/// and no wider than 400 px (for desktop browsers).
class AuthLayout extends StatelessWidget {
  const AuthLayout({required this.title, required this.child, super.key});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}
