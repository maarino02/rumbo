import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/features/events/domain/event_change.dart';
import 'package:rumbo/features/events/domain/event_failure.dart';
import 'package:rumbo/features/events/domain/member_role.dart';
import 'package:rumbo/features/events/domain/members_change.dart';
import 'package:rumbo/features/events/presentation/event_detail_screen.dart';
import 'package:rumbo/features/events/presentation/event_failure_message.dart';
import 'package:rumbo/features/events/presentation/event_form_screen.dart';
import 'package:rumbo/features/profile/domain/profile.dart';

import '../../../helpers/fake_auth_repository.dart';
import '../../../helpers/fake_events_repository.dart';
import '../../../helpers/fake_profile_repository.dart';

final _luis = Profile(
  id: 'user-2',
  displayName: 'Luis',
  updatedAt: DateTime.utc(2026, 12, 2),
);

/// Opens the ⋮ menu of the event.
Future<void> _openMenu(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Más opciones'));
  await tester.pumpAndSettle();
}

/// Taps [label] and waits for what it opens or does.
Future<void> _tap(WidgetTester tester, String label) async {
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

const _notFound = 'Esta quedada no existe o ya no tienes acceso.';

void main() {
  late FakeAuthRepository auth;
  late FakeEventsRepository events;

  setUp(() => auth = FakeAuthRepository(user: testUser));
  tearDown(() => auth.close());

  Future<void> openEvent(WidgetTester tester) =>
      pumpAppAt(tester, auth, events: events, location: '/events/event-1');

  group('as the organizer', () {
    setUp(() {
      // Ana (the signed-in user) organizes "Cena"; Luis is an attendee.
      events = FakeEventsRepository([testEvent()]);
      events.members['event-1'] = [
        testMember(),
        testMember(id: 'member-2', profile: _luis, role: MemberRole.attendee),
      ];
    });

    testWidgets('the menu offers to edit and delete', (tester) async {
      await openEvent(tester);
      await _openMenu(tester);

      expect(find.text('Editar'), findsOneWidget);
      expect(find.text('Borrar quedada'), findsOneWidget);
      expect(find.text('Abandonar quedada'), findsNothing);
    });

    testWidgets('edit opens the form with the event', (tester) async {
      await openEvent(tester);
      await _openMenu(tester);
      await _tap(tester, 'Editar');

      expect(find.byType(EventFormScreen), findsOneWidget);
      expect(find.widgetWithText(TextFormField, 'Cena'), findsOneWidget);
      expect(currentLocation(tester).path, '/events/event-1/edit');
    });

    testWidgets('cancelling the deletion keeps the event', (tester) async {
      await openEvent(tester);
      await _openMenu(tester);
      await _tap(tester, 'Borrar quedada');
      await _tap(tester, 'Cancelar');

      expect(events.events, isNotEmpty);
      expect(find.byType(EventDetailScreen), findsOneWidget);
    });

    testWidgets('deletes the event and goes home', (tester) async {
      await openEvent(tester);
      await _openMenu(tester);
      await _tap(tester, 'Borrar quedada');
      await _tap(tester, 'Borrar');

      expect(events.events, isEmpty);
      expect(currentLocation(tester).path, '/');
      expect(find.text('Quedada borrada'), findsOneWidget);
      expect(find.text('Aún no tienes quedadas'), findsOneWidget);
    });

    testWidgets('goes home even if the notices come before the answer', (
      tester,
    ) async {
      events.deleteAnswer = Completer();
      await openEvent(tester);
      await _openMenu(tester);
      await _tap(tester, 'Borrar quedada');
      await _tap(tester, 'Borrar');
      events
        ..emitMembers(const MemberRemoved('member-1'))
        ..emit(const EventDeleted());
      await tester.pumpAndSettle();

      expect(find.text(_notFound), findsNothing);

      events.deleteAnswer!.complete();
      await tester.pumpAndSettle();

      expect(currentLocation(tester).path, '/');
      expect(find.text('Quedada borrada'), findsOneWidget);
    });

    testWidgets('a deletion whose answer is lost shows the event is gone', (
      tester,
    ) async {
      events.deleteAnswer = Completer();
      await openEvent(tester);
      await _openMenu(tester);
      await _tap(tester, 'Borrar quedada');
      await _tap(tester, 'Borrar');
      events.emit(const EventDeleted());
      await tester.pumpAndSettle();

      events.deleteAnswer!.completeError(EventFailure.network);
      await tester.pumpAndSettle();

      expect(find.text(_notFound), findsOneWidget);
    });

    testWidgets('a failed deletion is reported', (tester) async {
      await openEvent(tester);
      events.failure = EventFailure.network;
      await _openMenu(tester);
      await _tap(tester, 'Borrar quedada');
      await _tap(tester, 'Borrar');

      expect(
        find.text(eventFailureMessage(EventFailure.network)),
        findsOneWidget,
      );
      expect(find.byType(EventDetailScreen), findsOneWidget);
    });

    testWidgets('removes an attendee', (tester) async {
      await openEvent(tester);

      // Only attendees have the button: not the organizer herself.
      expect(find.byTooltip('Opciones de Ana'), findsNothing);
      // Below the bottom of the test screen: scroll to it, and draw the
      // frame where it has moved before tapping it.
      await tester.ensureVisible(find.byTooltip('Opciones de Luis'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Opciones de Luis'));
      await tester.pumpAndSettle();
      await _tap(tester, 'Quitar de la quedada');
      expect(find.text('¿Quitar a Luis?'), findsOneWidget);
      await _tap(tester, 'Quitar');

      expect(find.text('Luis'), findsNothing);
      expect(events.members['event-1']!.length, 1);
    });
  });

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

    testWidgets('the menu only offers to leave', (tester) async {
      await openEvent(tester);
      await _openMenu(tester);

      expect(find.text('Abandonar quedada'), findsOneWidget);
      expect(find.text('Editar'), findsNothing);
      expect(find.text('Borrar quedada'), findsNothing);
      // And no button to remove other members.
      expect(find.byTooltip('Opciones de Luis'), findsNothing);
    });

    testWidgets('leaves the event and goes home', (tester) async {
      await openEvent(tester);
      await _openMenu(tester);
      await _tap(tester, 'Abandonar quedada');
      await _tap(tester, 'Abandonar');

      expect(events.members['event-1']!.map((m) => m.id), ['member-1']);
      expect(currentLocation(tester).path, '/');
      expect(find.text('Has abandonado la quedada'), findsOneWidget);
    });

    testWidgets('goes home even if the notice comes before the answer', (
      tester,
    ) async {
      events.deleteAnswer = Completer();
      await openEvent(tester);
      await _openMenu(tester);
      await _tap(tester, 'Abandonar quedada');
      await _tap(tester, 'Abandonar');
      // The event is already hidden from the user.
      events
        ..events = []
        ..emitMembers(const MemberRemoved('member-2'));
      await tester.pumpAndSettle();

      expect(find.text(_notFound), findsNothing);

      events.deleteAnswer!.complete();
      await tester.pumpAndSettle();

      expect(currentLocation(tester).path, '/');
      expect(find.text('Has abandonado la quedada'), findsOneWidget);
    });
  });
}
