import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/app/app.dart';
import 'package:rumbo/features/home/presentation/home_screen.dart';

void main() {
  testWidgets('starts on the home screen and shows the app name', (
    tester,
  ) async {
    await tester.pumpWidget(const RumboApp());

    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.text('Rumbo'), findsOneWidget);
  });
}
