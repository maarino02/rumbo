import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/features/home/presentation/home_screen.dart';
import 'package:rumbo/features/profile/presentation/profile_screen.dart';

import '../../../helpers/fake_auth_repository.dart';

void main() {
  testWidgets('shows the initial of the name and opens the profile', (
    tester,
  ) async {
    final auth = FakeAuthRepository(user: testUser);
    addTearDown(auth.close);
    await pumpAppAt(tester, auth);

    expect(find.text('A'), findsOneWidget);

    await tester.tap(find.byTooltip('Tu perfil'));
    await tester.pumpAndSettle();
    expect(find.byType(ProfileScreen), findsOneWidget);

    // /profile is a sub-route of home: there is a way back.
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.byType(HomeScreen), findsOneWidget);
  });
}
