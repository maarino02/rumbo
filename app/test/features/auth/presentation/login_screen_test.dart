import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/core/config/web_url_provider.dart';
import 'package:rumbo/core/presentation/link_launcher.dart';
import 'package:rumbo/features/auth/domain/auth_failure.dart';
import 'package:rumbo/features/auth/presentation/auth_failure_message.dart';
import 'package:rumbo/features/auth/presentation/login_screen.dart';
import 'package:rumbo/features/auth/presentation/register_screen.dart';
import 'package:rumbo/features/home/presentation/home_screen.dart';

import '../../../helpers/fake_auth_repository.dart';

final _email = find.widgetWithText(TextFormField, 'Correo electrónico');
final _password = find.widgetWithText(TextFormField, 'Contraseña');
final _submit = find.widgetWithText(FilledButton, 'Entrar');

void main() {
  late FakeAuthRepository auth;

  setUp(() => auth = FakeAuthRepository());
  tearDown(() => auth.close());

  testWidgets('shows the errors under the fields and does not send', (
    tester,
  ) async {
    await pumpAppAt(tester, auth, location: '/login');

    await tester.tap(_submit);
    await tester.pump();

    expect(find.text('Escribe tu correo'), findsOneWidget);
    expect(find.text('Escribe tu contraseña'), findsOneWidget);
    expect(auth.lastCall, isNull);
  });

  testWidgets('signs in with what was typed and goes home', (tester) async {
    await pumpAppAt(tester, auth, location: '/login');

    await tester.enterText(_email, 'ana@example.com');
    await tester.enterText(_password, 'password123');
    await tester.tap(_submit);
    await tester.pumpAndSettle();

    expect(auth.lastCall, {
      'email': 'ana@example.com',
      'password': 'password123',
    });
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('disables the button while signing in', (tester) async {
    auth.pending = Completer<void>();
    await pumpAppAt(tester, auth, location: '/login');

    await tester.enterText(_email, 'ana@example.com');
    await tester.enterText(_password, 'password123');
    await tester.tap(_submit);
    await tester.pump();

    final button = tester.widget<FilledButton>(find.byType(FilledButton));
    expect(button.onPressed, isNull);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    auth.pending!.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('shows the message of the failure and stays', (tester) async {
    auth.failure = AuthFailure.invalidCredentials;
    await pumpAppAt(tester, auth, location: '/login');

    await tester.enterText(_email, 'ana@example.com');
    await tester.enterText(_password, 'wrong-password');
    await tester.tap(_submit);
    await tester.pumpAndSettle();

    expect(
      find.text(authFailureMessage(AuthFailure.invalidCredentials)),
      findsOneWidget,
    );
    expect(find.byType(LoginScreen), findsOneWidget);
  });

  testWidgets('keeps "from" when going to sign-up', (tester) async {
    await pumpAppAt(tester, auth, location: '/login?from=%2Fevent%2Fabc');

    await tester.tap(find.text('¿No tienes cuenta? Crea una'));
    await tester.pumpAndSettle();

    expect(find.byType(RegisterScreen), findsOneWidget);
    expect(currentLocation(tester).queryParameters['from'], '/event/abc');
  });

  testWidgets('shows and hides the password', (tester) async {
    await pumpAppAt(tester, auth, location: '/login');

    bool obscured() => tester
        .widget<EditableText>(
          find.descendant(of: _password, matching: find.byType(EditableText)),
        )
        .obscureText;

    expect(obscured(), isTrue);
    await tester.tap(find.byTooltip('Mostrar contraseña'));
    await tester.pump();
    expect(obscured(), isFalse);
  });

  testWidgets('on the web, leads to the page about Rumbo', (tester) async {
    final about = Uri.parse('https://rumbo.test/about/');
    final opened = <Uri>[];
    await pumpAppAt(
      tester,
      auth,
      location: '/login',
      overrides: [
        aboutUrlProvider.overrideWithValue(about),
        linkLauncherProvider.overrideWithValue((url) async {
          opened.add(url);
          return true;
        }),
      ],
    );

    final link = find.text('¿Qué es Rumbo?');
    await tester.ensureVisible(link);
    await tester.pump();
    await tester.tap(link);

    expect(opened, [about]);
  });

  testWidgets('outside the web, does not offer that page', (tester) async {
    await pumpAppAt(tester, auth, location: '/login');

    expect(find.text('¿Qué es Rumbo?'), findsNothing);
  });
}
