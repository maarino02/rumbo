import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/app/app.dart';
import 'package:rumbo/features/home/presentation/home_screen.dart';

void main() {
  testWidgets('starts on the home screen and shows the app name', (
    tester,
  ) async {
    // Same setup as main.dart, so the test runs the app as users see it.
    await tester.pumpWidget(const ProviderScope(child: RumboApp()));

    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.text('Rumbo'), findsOneWidget);
  });
}
