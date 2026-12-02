import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/features/auth/presentation/login_screen.dart';

import '../../../helpers/fake_auth_repository.dart';

void main() {
  testWidgets('signs out and goes to sign-in', (tester) async {
    final auth = FakeAuthRepository(user: testUser);
    addTearDown(auth.close);
    await pumpAppAt(tester, auth);

    await tester.tap(find.byTooltip('Cerrar sesión'));
    await tester.pumpAndSettle();

    expect(auth.currentUser, isNull);
    expect(find.byType(LoginScreen), findsOneWidget);
  });
}
