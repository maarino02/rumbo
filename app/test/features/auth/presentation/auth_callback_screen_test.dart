import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/features/auth/domain/auth_failure.dart';
import 'package:rumbo/features/auth/presentation/auth_callback_screen.dart';
import 'package:rumbo/features/auth/presentation/auth_failure_message.dart';
import 'package:rumbo/features/auth/presentation/login_screen.dart';
import 'package:rumbo/features/home/presentation/home_screen.dart';

import '../../../helpers/fake_auth_repository.dart';

final _invalidLink = find.text(authFailureMessage(AuthFailure.invalidLink));

void main() {
  late FakeAuthRepository auth;

  setUp(() => auth = FakeAuthRepository());
  tearDown(() => auth.close());

  testWidgets('waits for the session and then goes home', (tester) async {
    await tester.pumpWidget(appWith(auth));
    await goTo(tester, '/auth-callback?code=abc', settle: false);

    expect(find.byType(AuthCallbackScreen), findsOneWidget);
    expect(find.text('Entrando…'), findsOneWidget);

    auth.emit(testUser);
    await tester.pumpAndSettle();

    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('explains an expired link from the URL', (tester) async {
    await tester.pumpWidget(appWith(auth));
    await goTo(
      tester,
      '/auth-callback?error=access_denied&error_code=otp_expired',
    );

    expect(_invalidLink, findsOneWidget);

    await tester.tap(find.text('Ir a iniciar sesión'));
    await tester.pumpAndSettle();
    expect(find.byType(LoginScreen), findsOneWidget);
  });

  testWidgets('explains a failed exchange', (tester) async {
    await tester.pumpWidget(appWith(auth));
    await goTo(tester, '/auth-callback?code=abc', settle: false);

    auth.failLink();
    await tester.pump();

    expect(_invalidLink, findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });
}
