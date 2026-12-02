import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/core/presentation/not_found_screen.dart';
import 'package:rumbo/features/auth/presentation/login_screen.dart';
import 'package:rumbo/features/home/presentation/home_screen.dart';

import '../helpers/fake_auth_repository.dart';

void main() {
  late FakeAuthRepository auth;

  tearDown(() => auth.close());

  testWidgets('shows the not found page for an unknown route and goes back '
      'home', (tester) async {
    auth = FakeAuthRepository(user: testUser);
    await tester.pumpWidget(appWith(auth));

    await goTo(tester, '/no-existe');

    expect(find.byType(NotFoundScreen), findsOneWidget);
    expect(find.text('Página no encontrada'), findsOneWidget);

    await tester.tap(find.text('Volver al inicio'));
    await tester.pumpAndSettle();

    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('starts on sign-in without a session', (tester) async {
    auth = FakeAuthRepository();
    await tester.pumpWidget(appWith(auth));
    await tester.pumpAndSettle();

    expect(find.byType(LoginScreen), findsOneWidget);
  });

  testWidgets('goes home on sign-in and back to sign-in on sign-out', (
    tester,
  ) async {
    auth = FakeAuthRepository();
    await tester.pumpWidget(appWith(auth));
    await tester.pumpAndSettle();

    auth.emit(testUser);
    await tester.pumpAndSettle();
    expect(find.byType(HomeScreen), findsOneWidget);

    auth.emit(null);
    await tester.pumpAndSettle();
    expect(find.byType(LoginScreen), findsOneWidget);
  });

  testWidgets('returns to the original location after signing in', (
    tester,
  ) async {
    auth = FakeAuthRepository();
    await tester.pumpWidget(appWith(auth));
    await tester.pumpAndSettle();

    // A private route that does not exist yet stands in for an invitation.
    await goTo(tester, '/no-existe');
    expect(find.byType(LoginScreen), findsOneWidget);

    auth.emit(testUser);
    await tester.pumpAndSettle();

    expect(find.byType(NotFoundScreen), findsOneWidget);
  });

  testWidgets('goes to "from" after signing in with an email link', (
    tester,
  ) async {
    auth = FakeAuthRepository();
    await tester.pumpWidget(appWith(auth));
    // As the link of the email opens the app: with the code and "from".
    await goTo(
      tester,
      '/auth-callback?code=abc&from=%2Fno-existe',
      settle: false,
    );

    auth.emit(testUser);
    await tester.pumpAndSettle();

    expect(find.byType(NotFoundScreen), findsOneWidget);
  });

  testWidgets('leaves sign-in for home when already signed in', (tester) async {
    auth = FakeAuthRepository(user: testUser);
    await tester.pumpWidget(appWith(auth));

    await goTo(tester, '/login');

    expect(find.byType(HomeScreen), findsOneWidget);
  });
}
