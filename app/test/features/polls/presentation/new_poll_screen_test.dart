import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/core/clock_provider.dart';
import 'package:rumbo/features/events/presentation/event_detail_screen.dart';
import 'package:rumbo/features/places/domain/place.dart';
import 'package:rumbo/features/polls/domain/poll_choice.dart';
import 'package:rumbo/features/polls/domain/poll_failure.dart';
import 'package:rumbo/features/polls/domain/poll_kind.dart';
import 'package:rumbo/features/polls/presentation/new_poll_screen.dart';
import 'package:rumbo/features/polls/presentation/poll_failure_message.dart';

import '../../../helpers/fake_auth_repository.dart';
import '../../../helpers/fake_events_repository.dart';
import '../../../helpers/fake_polls_repository.dart';

/// "Now" in these tests, in local time: the default closing is two days
/// later (3 January, 10:00) and the first date proposed, the day after at
/// 20:00 (4 January).
final _now = DateTime(2099, 1, 1, 10);

final _placeName = find.widgetWithText(TextField, 'Nombre del lugar');

/// Taps [finder] after scrolling to it: the form may be taller than the test
/// screen.
Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// Adds a date: day [day] of January 2099 (or the day the picker suggests)
/// and the time it suggests (20:00 for a new option).
Future<void> _addDate(WidgetTester tester, {int? day}) async {
  await _tap(tester, find.text('Añadir fecha'));
  if (day != null) await _tap(tester, find.text('$day'));
  await _tap(tester, find.text('ACEPTAR')); // Date picker.
  await _tap(tester, find.text('ACEPTAR')); // Time picker.
}

/// Adds a place with only a name, written in the place picker.
Future<void> _addPlace(WidgetTester tester, String name) async {
  await _tap(tester, find.text('Añadir sitio'));
  await tester.enterText(_placeName, name);
  // A frame, as after every key a user presses: it enables "Usar".
  await tester.pump();
  await _tap(tester, find.text('Usar'));
}

void main() {
  late FakeAuthRepository auth;
  late FakeEventsRepository events;
  late FakePollsRepository polls;

  setUp(() {
    auth = FakeAuthRepository(user: testUser);
    events = FakeEventsRepository([testEvent(undated: true)]);
    events.members['event-1'] = [testMember()];
    polls = FakePollsRepository();
  });
  tearDown(() => auth.close());

  Future<void> openForm(WidgetTester tester, String kind) => pumpAppAt(
    tester,
    auth,
    events: events,
    polls: polls,
    location: '/events/event-1/polls/new?kind=$kind',
    overrides: [clockProvider.overrideWithValue(() => _now)],
  );

  group('a date poll', () {
    testWidgets('is created with its dates in order', (tester) async {
      await openForm(tester, 'date');

      expect(find.text('Proponer fechas'), findsOneWidget);
      // 3 January 2099 is a Saturday. No year: it is the year of "now".
      expect(find.text('sáb, 3 ene, 10:00'), findsOneWidget);

      await _addDate(tester);
      await _addDate(tester, day: 5);
      expect(find.text('dom, 4 ene, 20:00'), findsOneWidget);
      expect(find.text('dom, 4 ene, 22:00'), findsOneWidget);
      expect(find.text('lun, 5 ene, 20:00'), findsOneWidget);

      await _tap(tester, find.text('Crear votación'));

      final created = polls.created.single;
      expect(created.eventId, 'event-1');
      expect(created.kind, PollKind.date);
      expect(created.closesAt, DateTime(2099, 1, 3, 10));
      expect(created.choices, [
        DateChoice(
          startsAt: DateTime(2099, 1, 4, 20),
          endsAt: DateTime(2099, 1, 4, 22),
        ),
        DateChoice(
          startsAt: DateTime(2099, 1, 5, 20),
          endsAt: DateTime(2099, 1, 5, 22),
        ),
      ]);
      // Back on the event, with the poll and a message.
      expect(find.byType(EventDetailScreen), findsOneWidget);
      expect(find.text('Votación creada'), findsOneWidget);
      expect(find.text('Fecha en votación'), findsOneWidget);
    });

    testWidgets('can mix dates with and without an end time', (tester) async {
      await openForm(tester, 'date');
      await _addDate(tester);
      await _addDate(tester, day: 5);

      await _tap(tester, find.text('Sin hora de fin').last);
      expect(find.text('Termina'), findsOneWidget);
      // The end follows the start here too.
      await _tap(tester, find.text('lun, 5 ene, 20:00'));
      await _tap(tester, find.text('6'));
      await _tap(tester, find.text('ACEPTAR'));
      await _tap(tester, find.text('ACEPTAR'));
      await _tap(tester, find.text('Crear votación'));

      expect(polls.created.single.choices, [
        DateChoice(
          startsAt: DateTime(2099, 1, 4, 20),
          endsAt: DateTime(2099, 1, 4, 22),
        ),
        DateChoice(
          startsAt: DateTime(2099, 1, 6, 20),
          endsAt: DateTime(2099, 1, 7, 4),
          openEnded: true,
        ),
      ]);
    });

    testWidgets('an option can get its end time back', (tester) async {
      await openForm(tester, 'date');
      await _addDate(tester);
      await _tap(tester, find.text('Sin hora de fin'));
      expect(find.text('Termina'), findsNothing);
      await _tap(tester, find.text('Sin hora de fin'));

      expect(find.text('dom, 4 ene, 22:00'), findsOneWidget);
    });

    testWidgets('needs two options', (tester) async {
      await openForm(tester, 'date');

      await _addDate(tester);
      await _tap(tester, find.text('Crear votación'));

      expect(find.text('Añade al menos 2 opciones'), findsOneWidget);
      expect(polls.created, isEmpty);
    });

    testWidgets('a date before the closing time is an error on it', (
      tester,
    ) async {
      await openForm(tester, 'date');

      await _addDate(tester);
      // 2 January, before the poll closes on the 3rd.
      await _addDate(tester, day: 2);
      await _tap(tester, find.text('Crear votación'));

      expect(
        find.text('Tiene que empezar después de que cierre la votación'),
        findsOneWidget,
      );
      expect(polls.created, isEmpty);
    });

    testWidgets('a repeated date is an error', (tester) async {
      await openForm(tester, 'date');

      await _addDate(tester);
      await _addDate(tester);
      await _tap(tester, find.text('Crear votación'));

      expect(find.text('Esta opción está repetida'), findsOneWidget);
      expect(polls.created, isEmpty);
    });

    testWidgets('closing the pickers adds nothing', (tester) async {
      await openForm(tester, 'date');

      await _tap(tester, find.text('Añadir fecha'));
      await _tap(tester, find.text('Cancelar'));

      expect(find.text('Fecha 1'), findsNothing);
    });

    testWidgets('an option can be removed', (tester) async {
      await openForm(tester, 'date');
      await _addDate(tester);
      await _addDate(tester, day: 5);

      await _tap(tester, find.byTooltip('Quitar la fecha 1'));

      expect(find.text('dom, 4 ene, 20:00'), findsNothing);
      expect(find.text('lun, 5 ene, 20:00'), findsOneWidget);
      expect(find.text('Fecha 2'), findsNothing);
    });

    testWidgets('no more than 10 options', (tester) async {
      await openForm(tester, 'date');

      for (var day = 4; day < 14; day++) {
        await _addDate(tester, day: day);
      }

      expect(find.text('Añadir fecha'), findsNothing);
      expect(find.text('Has llegado al máximo de 10.'), findsOneWidget);
    });

    testWidgets('shows why the server rejected it', (tester) async {
      await openForm(tester, 'date');
      await _addDate(tester);
      await _addDate(tester, day: 5);
      polls.failure = PollFailure.invalidData;

      await _tap(tester, find.text('Crear votación'));

      expect(
        find.text(pollFailureMessage(PollFailure.invalidData)),
        findsOneWidget,
      );
      expect(find.byType(NewPollScreen), findsOneWidget);
    });
  });

  group('a place poll', () {
    testWidgets('is created with its places in order', (tester) async {
      await openForm(tester, 'place');

      expect(find.text('Proponer sitios'), findsOneWidget);
      await _addPlace(tester, 'Casa de Ana');
      await _addPlace(tester, 'Bar Pepe');
      await _tap(tester, find.text('Crear votación'));

      final created = polls.created.single;
      expect(created.kind, PollKind.place);
      expect(created.choices, const [
        PlaceChoice(Place(name: 'Casa de Ana')),
        PlaceChoice(Place(name: 'Bar Pepe')),
      ]);
    });

    testWidgets('a place can be removed', (tester) async {
      await openForm(tester, 'place');
      await _addPlace(tester, 'Casa de Ana');

      await _tap(tester, find.byTooltip('Quitar Casa de Ana'));

      expect(find.text('Casa de Ana'), findsNothing);
    });
  });

  testWidgets('an unknown kind goes back to the event', (tester) async {
    await openForm(tester, 'hora');

    expect(find.byType(NewPollScreen), findsNothing);
    expect(find.byType(EventDetailScreen), findsOneWidget);
    expect(currentLocation(tester).path, '/events/event-1');
  });
}
