import 'package:material_ui/material_ui.dart';

/// First screen of the app. For now it only shows the app name.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Text('Rumbo', style: Theme.of(context).textTheme.displayMedium),
      ),
    );
  }
}
