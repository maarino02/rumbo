import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/features/events/domain/event_failure.dart';
import 'package:rumbo/features/events/domain/member_role.dart';
import 'package:rumbo/features/events/presentation/event_failure_message.dart';
import 'package:rumbo/features/profile/domain/profile.dart';

import '../../../helpers/fake_auth_repository.dart';
import '../../../helpers/fake_events_repository.dart';
import '../../../helpers/fake_profile_repository.dart';

final _luis = Profile(
  id: 'user-2',
  displayName: 'Luis',
  updatedAt: DateTime.utc(2026, 12, 2),
);

void main() {
  late FakeAuthRepository auth;
  late FakeEventsRepository events;

  /// The text the app put in the clipboard.
  String? copied;

  setUp(() {
    auth = FakeAuthRepository(user: testUser);
    copied = null;
  });
  tearDown(() => auth.close());

  Future<void> openEvent(WidgetTester tester) async {
    // The clipboard is a platform channel: in a test there is no platform,
    // so the call is answered here and its text kept.
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map<Object?, Object?>)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await pumpAppAt(tester, auth, events: events, location: '/events/event-1');
  }

  Future<void> changeLink(WidgetTester tester, {required bool confirm}) async {
    await tester.tap(find.byTooltip('Más opciones'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cambiar enlace'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(confirm ? 'Cambiar' : 'Cancelar'));
    await tester.pumpAndSettle();
  }

  group('as an attendee', () {
    setUp(() {
      // Luis organizes; Ana (the signed-in user) is an attendee.
      events = FakeEventsRepository([testEvent(organizerId: 'user-2')]);
      events.members['event-1'] = [
        testMember(profile: _luis),
        testMember(
          id: 'member-2',
          profile: testProfile,
          role: MemberRole.attendee,
        ),
      ];
    });

    testWidgets('shows the link and copies the invitation', (tester) async {
      await openEvent(tester);

      expect(
        find.text('$testWebUrl/invite/?code=code-event-1'),
        findsOneWidget,
      );

      await tester.tap(find.text('Copiar invitación'));
      await tester.pumpAndSettle();

      expect(
        copied,
        'Te invito a «Cena» en Rumbo: $testWebUrl/invite/?code=code-event-1',
      );
      expect(find.text('Invitación copiada'), findsOneWidget);
    });

    testWidgets('cannot change the link', (tester) async {
      await openEvent(tester);
      await tester.tap(find.byTooltip('Más opciones'));
      await tester.pumpAndSettle();

      expect(find.text('Cambiar enlace'), findsNothing);
    });
  });

  group('as the organizer', () {
    setUp(() {
      events = FakeEventsRepository([testEvent()]);
      events.members['event-1'] = [testMember()];
    });

    testWidgets('changes the link and shows the new one', (tester) async {
      await openEvent(tester);

      await changeLink(tester, confirm: true);

      expect(events.regenerations, 1);
      expect(find.text('Enlace cambiado'), findsOneWidget);
      expect(
        find.text('$testWebUrl/invite/?code=regenerated-1'),
        findsOneWidget,
      );
    });

    testWidgets('cancelling keeps the link', (tester) async {
      await openEvent(tester);

      await changeLink(tester, confirm: false);

      expect(events.regenerations, 0);
      expect(
        find.text('$testWebUrl/invite/?code=code-event-1'),
        findsOneWidget,
      );
    });

    testWidgets('a failed change is reported', (tester) async {
      await openEvent(tester);
      events.failure = EventFailure.network;

      await changeLink(tester, confirm: true);

      expect(
        find.text(eventFailureMessage(EventFailure.network)),
        findsOneWidget,
      );
    });
  });
}
