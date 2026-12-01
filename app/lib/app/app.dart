import 'package:material_ui/material_ui.dart';
import 'package:rumbo/features/home/presentation/home_screen.dart';

/// Root widget of the app.
///
/// Configures app-wide settings (title, and later the theme and the router)
/// and shows the first screen.
class RumboApp extends StatelessWidget {
  const RumboApp({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(title: 'Rumbo', home: HomeScreen());
  }
}
