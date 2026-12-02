import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/features/auth/domain/auth_failure.dart';
import 'package:rumbo/features/auth/presentation/auth_failure_message.dart';
import 'package:rumbo/features/auth/presentation/login_screen.dart';
import 'package:rumbo/features/auth/presentation/magic_link_screen.dart';

import '../../../helpers/fake_auth_repository.dart';

final _email = find.widgetWithText(TextFormField, 'Correo electrónico');
final _send = find.widgetWithText(FilledButton, 'Enviarme el enlace');

void main() {
  late FakeAuthRepository auth;

  setUp(() => auth = FakeAuthRepository());
  tearDown(() => auth.close());

  testWidgets('opens from sign-in with the typed email and "from"', (
    tester,
  ) async {
    await pumpAppAt(tester, auth, location: '/login?from=%2Fevent%2Fabc');

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Correo electrónico'),
      'ana@example.com',
    );
    await tester.tap(find.text('Entrar con un enlace por correo'));
    await tester.pumpAndSettle();

    expect(find.byType(MagicLinkScreen), findsOneWidget);
    expect(find.text('ana@example.com'), findsOneWidget);
    expect(currentLocation(tester).queryParameters['from'], '/event/abc');
    // The email is not in the URL.
    expect(currentLocation(tester).toString(), isNot(contains('ana')));
  });

  testWidgets('validates the email before sending', (tester) async {
    await pumpAppAt(tester, auth, location: '/magic-link');

    await tester.tap(_send);
    await tester.pump();

    expect(find.text('Escribe tu correo'), findsOneWidget);
    expect(auth.lastCall, isNull);
  });

  testWidgets('sends the link with "from" and asks to check the email', (
    tester,
  ) async {
    await pumpAppAt(tester, auth, location: '/magic-link?from=%2Fevent%2Fabc');

    await tester.enterText(_email, ' ana@example.com ');
    await tester.tap(_send);
    await tester.pumpAndSettle();

    expect(auth.lastMethod, 'sendMagicLink');
    expect(auth.lastCall, {'email': 'ana@example.com', 'from': '/event/abc'});
    expect(find.text('Revisa tu correo'), findsOneWidget);
    expect(
      find.textContaining('Si ana@example.com tiene una cuenta'),
      findsOneWidget,
    );
  });

  testWidgets('sends the link again', (tester) async {
    await pumpAppAt(tester, auth, location: '/magic-link');
    await tester.enterText(_email, 'ana@example.com');
    await tester.tap(_send);
    await tester.pumpAndSettle();
    auth.lastCall = null;

    await tester.tap(find.text('Volver a enviar'));
    await tester.pumpAndSettle();

    expect(auth.lastCall, {'email': 'ana@example.com'});
    expect(find.text('Te lo hemos vuelto a enviar.'), findsOneWidget);
  });

  testWidgets('shows why it could not send it again', (tester) async {
    await pumpAppAt(tester, auth, location: '/magic-link');
    await tester.enterText(_email, 'ana@example.com');
    await tester.tap(_send);
    await tester.pumpAndSettle();

    auth.failure = AuthFailure.tooManyRequests;
    await tester.tap(find.text('Volver a enviar'));
    await tester.pumpAndSettle();

    expect(
      find.text(authFailureMessage(AuthFailure.tooManyRequests)),
      findsOneWidget,
    );
    expect(find.text('Te lo hemos vuelto a enviar.'), findsNothing);
  });

  testWidgets('disables the button while sending', (tester) async {
    auth.pending = Completer<void>();
    await pumpAppAt(tester, auth, location: '/magic-link');

    await tester.enterText(_email, 'ana@example.com');
    await tester.tap(_send);
    await tester.pump();

    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );

    auth.pending!.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('goes back to sign-in with a password', (tester) async {
    await pumpAppAt(tester, auth, location: '/magic-link');

    await tester.tap(find.text('Entrar con contraseña'));
    await tester.pumpAndSettle();

    expect(find.byType(LoginScreen), findsOneWidget);
  });
}
