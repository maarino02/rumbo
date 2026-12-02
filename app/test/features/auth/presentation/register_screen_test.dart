import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/features/auth/domain/auth_failure.dart';
import 'package:rumbo/features/auth/domain/sign_up_result.dart';
import 'package:rumbo/features/auth/presentation/auth_failure_message.dart';
import 'package:rumbo/features/auth/presentation/login_screen.dart';
import 'package:rumbo/features/home/presentation/home_screen.dart';

import '../../../helpers/fake_auth_repository.dart';

final _name = find.widgetWithText(TextFormField, 'Nombre');
final _email = find.widgetWithText(TextFormField, 'Correo electrónico');
final _password = find.widgetWithText(TextFormField, 'Contraseña');
final _submit = find.widgetWithText(FilledButton, 'Crear cuenta');

Future<void> _fillAndSubmit(WidgetTester tester) async {
  await tester.enterText(_name, 'Ana');
  await tester.enterText(_email, 'ana@example.com ');
  await tester.enterText(_password, 'password123');
  await tester.tap(_submit);
  await tester.pumpAndSettle();
}

void main() {
  late FakeAuthRepository auth;

  setUp(() => auth = FakeAuthRepository());
  tearDown(() => auth.close());

  testWidgets('validates every field before sending', (tester) async {
    await pumpAppAt(tester, auth, location: '/register');

    await tester.enterText(_name, '   ');
    await tester.enterText(_email, 'ana@');
    await tester.enterText(_password, 'short');
    await tester.tap(_submit);
    await tester.pump();

    expect(find.text('Escribe tu nombre'), findsOneWidget);
    expect(find.text('Escribe un correo válido'), findsOneWidget);
    expect(find.text('Usa al menos 8 caracteres'), findsOneWidget);
    expect(auth.lastCall, isNull);
  });

  testWidgets('asks to check the email after signing up', (tester) async {
    await pumpAppAt(tester, auth, location: '/register');

    await _fillAndSubmit(tester);

    expect(auth.lastCall, {
      'email': 'ana@example.com ',
      'password': 'password123',
      'displayName': 'Ana',
    });
    expect(find.text('Revisa tu correo'), findsOneWidget);
    expect(find.textContaining('ana@example.com.'), findsOneWidget);

    await tester.tap(find.text('Ir a iniciar sesión'));
    await tester.pumpAndSettle();
    expect(find.byType(LoginScreen), findsOneWidget);
  });

  testWidgets('passes "from" and sends the confirmation again', (tester) async {
    await pumpAppAt(tester, auth, location: '/register?from=%2Fevent%2Fabc');
    await _fillAndSubmit(tester);
    expect(auth.lastCall?['from'], '/event/abc');

    await tester.tap(find.text('Volver a enviar'));
    await tester.pumpAndSettle();

    expect(auth.lastMethod, 'resendConfirmation');
    expect(auth.lastCall, {'email': 'ana@example.com', 'from': '/event/abc'});
    expect(find.text('Te lo hemos vuelto a enviar.'), findsOneWidget);
  });

  testWidgets('goes home when no confirmation is needed', (tester) async {
    auth.signUpResult = SignUpResult.signedIn;
    await pumpAppAt(tester, auth, location: '/register');

    await _fillAndSubmit(tester);

    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('shows the message of the failure', (tester) async {
    auth.failure = AuthFailure.weakPassword;
    await pumpAppAt(tester, auth, location: '/register');

    await _fillAndSubmit(tester);

    expect(
      find.text(authFailureMessage(AuthFailure.weakPassword)),
      findsOneWidget,
    );
  });

  testWidgets('keeps "from" when going to sign-in', (tester) async {
    await pumpAppAt(tester, auth, location: '/register?from=%2Fevent%2Fabc');

    await tester.tap(find.text('¿Ya tienes cuenta? Inicia sesión'));
    await tester.pumpAndSettle();

    expect(find.byType(LoginScreen), findsOneWidget);
    expect(currentLocation(tester).queryParameters['from'], '/event/abc');
  });
}
