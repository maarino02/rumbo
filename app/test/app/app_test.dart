import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/features/home/presentation/home_screen.dart';

import '../helpers/fake_auth_repository.dart';

void main() {
  testWidgets('starts on the home screen with the events of the user', (
    tester,
  ) async {
    // Same setup as main.dart, with a signed-in user instead of Supabase.
    final auth = FakeAuthRepository(user: testUser);
    addTearDown(auth.close);
    await tester.pumpWidget(appWith(auth));

    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.text('Mis quedadas'), findsOneWidget);
  });
}
