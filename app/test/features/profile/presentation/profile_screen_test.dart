import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/features/auth/domain/auth_failure.dart';
import 'package:rumbo/features/auth/presentation/auth_failure_message.dart';
import 'package:rumbo/features/auth/presentation/login_screen.dart';
import 'package:rumbo/features/locations/domain/travel_mode.dart';
import 'package:rumbo/features/locations/presentation/sharing_notifier.dart';
import 'package:rumbo/features/profile/domain/profile.dart';
import 'package:rumbo/features/profile/domain/profile_failure.dart';
import 'package:rumbo/features/profile/presentation/avatar_picker.dart';
import 'package:rumbo/features/profile/presentation/profile_failure_message.dart';
import 'package:rumbo/features/profile/presentation/profile_provider.dart';
import 'package:rumbo/features/profile/presentation/profile_screen.dart';

import '../../../helpers/fake_auth_repository.dart';
import '../../../helpers/fake_locations_repository.dart';
import '../../../helpers/fake_notifications.dart';
import '../../../helpers/fake_profile_repository.dart';

final _name = find.widgetWithText(TextFormField, 'Nombre');
final _save = find.widgetWithText(FilledButton, 'Guardar nombre');

String _nameText(WidgetTester tester) =>
    tester.widget<TextFormField>(_name).controller!.text;

/// The state of the profile right after signing out: loaded, and null.
class _SignedOutProfile extends ProfileNotifier {
  @override
  Future<Profile?> build() async => null;
}

void main() {
  late FakeAuthRepository auth;
  late FakeProfileRepository profiles;

  setUp(() {
    auth = FakeAuthRepository(user: testUser);
    profiles = FakeProfileRepository();
  });
  tearDown(() => auth.close());

  Future<void> openProfile(
    WidgetTester tester, {
    FakeLocationsRepository? locations,
  }) => pumpAppAt(
    tester,
    auth,
    profiles: profiles,
    location: '/profile',
    locations: locations,
  );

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

  testWidgets('signing out first deletes the position being shared', (
    tester,
  ) async {
    final locations = FakeLocationsRepository()..stopPending = Completer();
    await openProfile(tester, locations: locations);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ProfileScreen)),
    );
    await container
        .read(sharingProvider.notifier)
        .start('event-1', TravelMode.walking);

    await tester.tap(find.text('Cerrar sesión'));
    await tester.pumpAndSettle();
    expect(locations.sent, ['stop event-1']);
    expect(auth.currentUser, isNotNull, reason: 'it still needs the session');

    locations.stopPending!.complete();
    await tester.pumpAndSettle();
    expect(auth.currentUser, isNull);
  });

  testWidgets('registers the device at startup and deletes it before signing '
      'out', (tester) async {
    final log = <String>[];
    final push = FakePushMessaging(isSupported: true, log: log)
      ..permission = true;
    await pumpAppAt(
      tester,
      auth,
      profiles: profiles,
      push: push,
      pushDevices: FakePushDevicesRepository(log: log),
      notificationSettings: FakeNotificationSettingsStore()
        ..choices[testUser.id] = true,
    );
    // No screen about notifications was opened.
    expect(log, ['fcm register', 'save fid-1']);
    log.clear();
    push.unregisterPending = Completer();

    await goTo(tester, '/profile');
    await tester.ensureVisible(find.text('Cerrar sesión'));
    await tester.tap(find.text('Cerrar sesión'));
    await tester.pump();
    await tester.pump();
    expect(log, ['delete fid-1', 'fcm unregister']);
    expect(auth.currentUser, isNotNull, reason: 'it still needs the session');

    push.unregisterPending!.complete();
    await tester.pumpAndSettle();
    expect(auth.currentUser, isNull);
  });

  group('photo', () {
    final jpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0]);

    /// Replaces the system gallery: returns [photo], or null as if the user
    /// closed the gallery.
    Override gallery(Uint8List? photo) =>
        avatarPickerProvider.overrideWithValue(() async => photo);

    bool showsPhoto(WidgetTester tester) => tester
        .widgetList<CircleAvatar>(find.byType(CircleAvatar))
        .any((avatar) => avatar.backgroundImage != null);

    testWidgets('uploads the chosen photo and shows it', (tester) async {
      await pumpAppAt(
        tester,
        auth,
        profiles: profiles,
        location: '/profile',
        overrides: [gallery(jpeg)],
      );
      expect(find.text('Quitar foto'), findsNothing);

      await tester.tap(find.text('Cambiar foto'));
      await tester.pumpAndSettle();

      expect(profiles.uploaded, jpeg);
      expect(showsPhoto(tester), isTrue);
      expect(find.text('Quitar foto'), findsOneWidget);
    });

    testWidgets('does nothing when the gallery is closed', (tester) async {
      await pumpAppAt(
        tester,
        auth,
        profiles: profiles,
        location: '/profile',
        overrides: [gallery(null)],
      );

      await tester.tap(find.text('Cambiar foto'));
      await tester.pumpAndSettle();

      expect(profiles.uploaded, isNull);
      expect(showsPhoto(tester), isFalse);
    });

    testWidgets('shows why the photo was not accepted', (tester) async {
      await pumpAppAt(
        tester,
        auth,
        profiles: profiles,
        location: '/profile',
        overrides: [gallery(jpeg)],
      );
      profiles.failure = ProfileFailure.unsupportedImage;

      await tester.tap(find.text('Cambiar foto'));
      await tester.pumpAndSettle();

      expect(
        find.text(profileFailureMessage(ProfileFailure.unsupportedImage)),
        findsOneWidget,
      );
    });

    testWidgets('removes the photo', (tester) async {
      await pumpAppAt(
        tester,
        auth,
        profiles: profiles,
        location: '/profile',
        overrides: [gallery(jpeg)],
      );
      await tester.tap(find.text('Cambiar foto'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Quitar foto'));
      await tester.pumpAndSettle();

      expect(showsPhoto(tester), isFalse);
      expect(find.text('Quitar foto'), findsNothing);
      // Back to the initial of the name.
      expect(find.text('A'), findsOneWidget);
    });
  });

  group('delete account', () {
    final word = find.widgetWithText(
      TextField,
      'Escribe BORRAR para confirmar',
    );
    final confirm = find.widgetWithText(FilledButton, 'Borrar cuenta');

    bool confirmEnabled(WidgetTester tester) =>
        tester.widget<FilledButton>(confirm).onPressed != null;

    Future<void> openDialog(WidgetTester tester) async {
      await tester.ensureVisible(find.text('Borrar cuenta'));
      await tester.tap(find.text('Borrar cuenta'));
      await tester.pumpAndSettle();
    }

    testWidgets('explains what happens and asks to type the word', (
      tester,
    ) async {
      await openProfile(tester);
      await openDialog(tester);

      expect(find.text('¿Borrar tu cuenta?'), findsOneWidget);
      expect(find.textContaining('No se puede deshacer'), findsOneWidget);
      expect(
        find.textContaining('pasarán a quien lleve más tiempo'),
        findsOneWidget,
      );
      expect(confirmEnabled(tester), isFalse);

      await tester.enterText(word, 'BORRA');
      await tester.pump();
      expect(confirmEnabled(tester), isFalse);

      // In any case, and with spaces around.
      await tester.enterText(word, ' borrar ');
      await tester.pump();
      expect(confirmEnabled(tester), isTrue);
    });

    testWidgets('cancelling deletes nothing', (tester) async {
      await openProfile(tester);
      await openDialog(tester);

      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();

      expect(auth.lastMethod, isNull);
      expect(auth.currentUser, isNotNull);
      expect(find.byType(ProfileScreen), findsOneWidget);
    });

    testWidgets('deletes the account, signs out and says so', (tester) async {
      await openProfile(tester);
      await openDialog(tester);

      await tester.enterText(word, 'BORRAR');
      await tester.pump();
      await tester.tap(confirm);
      await tester.pumpAndSettle();

      expect(auth.accountDeleted, isTrue);
      expect(auth.currentUser, isNull);
      expect(find.byType(LoginScreen), findsOneWidget);
      expect(find.text('Tu cuenta se ha borrado'), findsOneWidget);
    });

    testWidgets('while deleting, the dialog cannot be closed', (tester) async {
      auth.pending = Completer();
      await openProfile(tester);
      await openDialog(tester);
      await tester.enterText(word, 'BORRAR');
      await tester.pump();

      await tester.tap(confirm);
      await tester.pump();
      // The button shows the progress instead of its text, and is disabled.
      final busy = find.ancestor(
        of: find.byType(CircularProgressIndicator),
        matching: find.byType(FilledButton),
      );
      expect(tester.widget<FilledButton>(busy).onPressed, isNull);

      // A tap outside the dialog.
      await tester.tapAt(const Offset(5, 5));
      await tester.pump();
      expect(find.text('¿Borrar tu cuenta?'), findsOneWidget);

      auth.pending!.complete();
      await tester.pumpAndSettle();
      expect(find.byType(LoginScreen), findsOneWidget);
    });

    testWidgets('when it fails, says why and keeps the account', (
      tester,
    ) async {
      auth.failure = AuthFailure.network;
      await openProfile(tester);
      await openDialog(tester);
      await tester.enterText(word, 'BORRAR');
      await tester.pump();

      await tester.tap(confirm);
      await tester.pumpAndSettle();

      expect(
        find.text(authFailureMessage(AuthFailure.network)),
        findsOneWidget,
      );
      expect(auth.currentUser, isNotNull);
      expect(confirmEnabled(tester), isTrue, reason: 'it can try again');

      auth.failure = null;
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      expect(auth.accountDeleted, isTrue);
      expect(find.byType(LoginScreen), findsOneWidget);
    });

    testWidgets('stops sharing the position only once the account is deleted', (
      tester,
    ) async {
      final locations = FakeLocationsRepository();
      auth.pending = Completer();
      await openProfile(tester, locations: locations);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ProfileScreen)),
      );
      await container
          .read(sharingProvider.notifier)
          .start('event-1', TravelMode.walking);
      await openDialog(tester);
      await tester.enterText(word, 'BORRAR');
      await tester.pump();

      await tester.tap(confirm);
      await tester.pump();
      expect(locations.sent, isNot(contains('stop event-1')));

      auth.pending!.complete();
      await tester.pumpAndSettle();
      expect(locations.sent, contains('stop event-1'));
      expect(auth.currentUser, isNull);
    });
  });

  // Through the router this screen is never shown without a session, so the
  // screen is pumped on its own.
  testWidgets('a null profile is not shown as loading', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [profileProvider.overrideWith(_SignedOutProfile.new)],
        child: const MaterialApp(home: ProfileScreen()),
      ),
    );
    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(_name, findsNothing);
  });
}
