import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/features/auth/presentation/login_screen.dart';
import 'package:rumbo/features/profile/domain/profile_failure.dart';
import 'package:rumbo/features/profile/presentation/profile_failure_message.dart';

import '../../../helpers/fake_auth_repository.dart';
import '../../../helpers/fake_profile_repository.dart';

final _name = find.widgetWithText(TextFormField, 'Nombre');
final _save = find.widgetWithText(FilledButton, 'Guardar nombre');

String _nameText(WidgetTester tester) =>
    tester.widget<TextFormField>(_name).controller!.text;

void main() {
  late FakeAuthRepository auth;
  late FakeProfileRepository profiles;

  setUp(() {
    auth = FakeAuthRepository(user: testUser);
    profiles = FakeProfileRepository();
  });
  tearDown(() => auth.close());

  Future<void> openProfile(WidgetTester tester) =>
      pumpAppAt(tester, auth, profiles: profiles, location: '/profile');

  testWidgets('shows the name and the email', (tester) async {
    await openProfile(tester);

    expect(_nameText(tester), 'Ana');
    expect(find.text('ana@example.com'), findsOneWidget);
  });

  testWidgets('saves a new name', (tester) async {
    await openProfile(tester);

    await tester.enterText(_name, ' Ana María ');
    await tester.tap(_save);
    await tester.pumpAndSettle();

    expect(find.text('Nombre guardado'), findsOneWidget);
    expect(_nameText(tester), 'Ana María');
  });

  testWidgets('validates the name before saving', (tester) async {
    await openProfile(tester);

    await tester.enterText(_name, '   ');
    await tester.tap(_save);
    await tester.pump();

    expect(find.text('Escribe tu nombre'), findsOneWidget);
    expect(find.text('Nombre guardado'), findsNothing);
  });

  testWidgets('shows why the name could not be saved', (tester) async {
    await openProfile(tester);
    profiles.failure = ProfileFailure.network;

    await tester.enterText(_name, 'Ana María');
    await tester.tap(_save);
    await tester.pumpAndSettle();

    expect(
      find.text(profileFailureMessage(ProfileFailure.network)),
      findsOneWidget,
    );
  });

  testWidgets('offers to retry when the profile does not load', (tester) async {
    profiles.failure = ProfileFailure.network;
    await openProfile(tester);

    expect(find.text('No hemos podido cargar tu perfil.'), findsOneWidget);

    profiles.failure = null;
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();

    expect(_name, findsOneWidget);
  });

  testWidgets('signs out and goes to sign-in', (tester) async {
    await openProfile(tester);

    await tester.tap(find.text('Cerrar sesión'));
    await tester.pumpAndSettle();

    expect(auth.currentUser, isNull);
    expect(find.byType(LoginScreen), findsOneWidget);
  });
}
