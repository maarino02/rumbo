import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/features/auth/domain/auth_failure.dart';
import 'package:rumbo/features/auth/presentation/auth_failure_message.dart';
import 'package:rumbo/features/auth/presentation/forgot_password_screen.dart';
import 'package:rumbo/features/auth/presentation/login_screen.dart';
import 'package:rumbo/features/auth/presentation/new_password_screen.dart';
import 'package:rumbo/features/home/presentation/home_screen.dart';
import 'package:rumbo/features/profile/presentation/profile_screen.dart';

import '../../../helpers/fake_auth_repository.dart';

final _email = find.widgetWithText(TextFormField, 'Correo electrónico');
final _send = find.widgetWithText(FilledButton, 'Enviarme el enlace');
final _password = find.widgetWithText(TextFormField, 'Contraseña nueva');
final _repeated = find.widgetWithText(TextFormField, 'Repite la contraseña');
final _save = find.widgetWithText(FilledButton, 'Guardar contraseña');

void main() {
  late FakeAuthRepository auth;

  tearDown(() => auth.close());

  group('forgot password', () {
    setUp(() => auth = FakeAuthRepository());

    testWidgets('opens from sign-in with the typed email, not in the URL', (
      tester,
    ) async {
      await pumpAppAt(tester, auth, location: '/login');
      await tester.enterText(_email, 'ana@example.com');
      await tester.tap(find.text('¿Has olvidado tu contraseña?'));
      await tester.pumpAndSettle();

      expect(find.byType(ForgotPasswordScreen), findsOneWidget);
      expect(find.text('ana@example.com'), findsOneWidget);
      expect(currentLocation(tester).toString(), '/forgot-password');
    });

    testWidgets('validates the email before sending', (tester) async {
      await pumpAppAt(tester, auth, location: '/forgot-password');
      await tester.tap(_send);
      await tester.pump();

      expect(find.text('Escribe tu correo'), findsOneWidget);
      expect(auth.lastCall, isNull);
    });

    testWidgets('sends the link and says the same with or without account', (
      tester,
    ) async {
      await pumpAppAt(tester, auth, location: '/forgot-password');
      await tester.enterText(_email, ' ana@example.com ');
      await tester.tap(_send);
      await tester.pumpAndSettle();

      expect(auth.lastMethod, 'sendPasswordReset');
      expect(auth.lastCall, {'email': 'ana@example.com'});
      expect(
        find.textContaining('Si ana@example.com tiene una cuenta'),
        findsOneWidget,
      );
    });

    testWidgets('shows why it could not send it', (tester) async {
      auth.failure = AuthFailure.tooManyRequests;
      await pumpAppAt(tester, auth, location: '/forgot-password');
      await tester.enterText(_email, 'ana@example.com');
      await tester.tap(_send);
      await tester.pumpAndSettle();

      expect(
        find.text(authFailureMessage(AuthFailure.tooManyRequests)),
        findsOneWidget,
      );
    });

    testWidgets('the link signs in and opens the new password', (tester) async {
      await tester.pumpWidget(appWith(auth));
      await goTo(
        tester,
        '/auth-callback?code=abc&from=%2Faccount%2Fpassword',
        settle: false,
      );
      auth.emit(testUser);
      await tester.pumpAndSettle();

      expect(find.byType(NewPasswordScreen), findsOneWidget);
    });

    testWidgets('without a session, the new password asks to sign in', (
      tester,
    ) async {
      await pumpAppAt(tester, auth, location: '/account/password');
      expect(find.byType(LoginScreen), findsOneWidget);
    });
  });

  group('new password', () {
    setUp(() => auth = FakeAuthRepository(user: testUser));

    testWidgets('opens from the profile, and back returns to it', (
      tester,
    ) async {
      await pumpAppAt(tester, auth, location: '/profile');
      final button = find.text('Cambiar contraseña');
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.byType(NewPasswordScreen), findsOneWidget);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.byType(ProfileScreen), findsOneWidget);
    });

    testWidgets('checks the length and that both are the same', (tester) async {
      await pumpAppAt(tester, auth, location: '/account/password');
      await tester.enterText(_password, 'corta');
      await tester.enterText(_repeated, 'otra');
      await tester.tap(_save);
      await tester.pump();

      expect(find.text('Usa al menos 8 caracteres'), findsOneWidget);
      expect(find.text('Las contraseñas no coinciden'), findsOneWidget);
      expect(auth.lastCall, isNull);
    });

    testWidgets('saves it, says so and goes home', (tester) async {
      await pumpAppAt(tester, auth, location: '/account/password');
      await tester.enterText(_password, 'nueva-clave');
      await tester.enterText(_repeated, 'nueva-clave');
      await tester.tap(_save);
      await tester.pumpAndSettle();

      expect(auth.lastMethod, 'updatePassword');
      expect(auth.lastCall, {'password': 'nueva-clave'});
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.textContaining('Contraseña cambiada'), findsOneWidget);
    });

    testWidgets('disables the button while saving', (tester) async {
      auth.pending = Completer<void>();
      await pumpAppAt(tester, auth, location: '/account/password');
      await tester.enterText(_password, 'nueva-clave');
      await tester.enterText(_repeated, 'nueva-clave');
      await tester.tap(_save);
      await tester.pump();

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      auth.pending!.complete();
      await tester.pumpAndSettle();
    });

    testWidgets('the same password as now stays on the screen', (tester) async {
      auth.failure = AuthFailure.samePassword;
      await pumpAppAt(tester, auth, location: '/account/password');
      await tester.enterText(_password, 'la-de-siempre');
      await tester.enterText(_repeated, 'la-de-siempre');
      await tester.tap(_save);
      await tester.pumpAndSettle();

      expect(find.byType(NewPasswordScreen), findsOneWidget);
      expect(
        find.text(authFailureMessage(AuthFailure.samePassword)),
        findsOneWidget,
      );
    });
  });
}
