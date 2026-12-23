import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/features/events/domain/event_change.dart';
import 'package:rumbo/features/events/domain/event_edit.dart';
import 'package:rumbo/features/events/domain/event_failure.dart';
import 'package:rumbo/features/events/presentation/event_dates.dart';
import 'package:rumbo/features/events/presentation/event_detail_screen.dart';
import 'package:rumbo/features/events/presentation/event_failure_message.dart';
import 'package:rumbo/features/events/presentation/event_form_screen.dart';
import 'package:rumbo/features/events/presentation/event_place_map.dart';
import 'package:rumbo/features/places/domain/place.dart';
import 'package:rumbo/features/polls/domain/poll.dart';
import 'package:rumbo/features/polls/domain/poll_choice.dart';
import 'package:rumbo/features/polls/domain/poll_failure.dart';
import 'package:rumbo/features/polls/domain/poll_kind.dart';
import 'package:rumbo/features/polls/domain/polls_change.dart';

import '../../../helpers/fake_auth_repository.dart';
import '../../../helpers/fake_events_repository.dart';
import '../../../helpers/fake_polls_repository.dart';

final _title = find.widgetWithText(TextFormField, 'Título');
final _description = find.widgetWithText(
  TextFormField,
  'Descripción (opcional)',
);
final _placeName = find.widgetWithText(TextField, 'Nombre del lugar');

const _plazaMayor = Place(
  name: 'Plaza Mayor',
  latitude: 40.4155,
  longitude: -3.7074,
);

/// Taps [finder] after scrolling to it: the form is taller than the test
/// screen.
Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// Writes [name] as the place in the picker that opens from [field], and
/// uses it.
Future<void> _writePlace(
  WidgetTester tester,
  String name, {
  String field = 'Elige un lugar',
}) async {
  await _tap(tester, find.text(field));
  await tester.enterText(_placeName, name);
  // A frame, as after every key a user presses: it enables "Usar".
  await tester.pump();
  await _tap(tester, find.text('Usar'));
}

/// Chooses day [day] of next month in the date picker that opens from
/// [field], and keeps the time the time picker suggests. Next month, so the
/// date is in the future whatever day the tests run.
///
/// The picker opens on the month of the date already chosen, if any: then
/// it is already on next month, and [changeMonth] must be false.
Future<void> _pickNextMonth(
  WidgetTester tester,
  String field,
  int day, {
  bool changeMonth = true,
}) async {
  await _tap(tester, find.text(field));
  if (changeMonth) await _tap(tester, find.byTooltip('Mes siguiente'));
  await _tap(tester, find.text('$day'));
  await _tap(tester, find.text('ACEPTAR')); // Date picker.
  await _tap(tester, find.text('ACEPTAR')); // Time picker.
}

/// Day [day] of next month at [hour], in local time.
DateTime _nextMonth(int day, int hour) {
  final now = DateTime.now();
  return DateTime(now.year, now.month + 1, day, hour);
}

void main() {
  late FakeAuthRepository auth;
  late FakeEventsRepository events;

  setUp(() {
    auth = FakeAuthRepository(user: testUser);
    events = FakeEventsRepository();
  });
  tearDown(() => auth.close());

  Future<void> openForm(WidgetTester tester) async {
    await pumpAppAt(tester, auth, events: events);
    await _tap(tester, find.text('Nueva quedada'));
  }

  testWidgets('the button on the home screen opens the form', (tester) async {
    await openForm(tester);

    expect(find.byType(EventFormScreen), findsOneWidget);
  });

  testWidgets('creates an event and opens it', (tester) async {
    await openForm(tester);

    await tester.enterText(_title, 'Cena');
    await tester.enterText(_description, 'Trae postre');
    // A place with only a name, written in the picker.
    await _writePlace(tester, ' Casa de Ana ');
    // The time picker suggests 20:00 for a start that was not chosen yet.
    await _pickNextMonth(tester, 'Elige cuándo empieza', 15);
    await _tap(tester, find.text('Crear quedada'));

    final created = events.created!;
    expect(created.title, 'Cena');
    expect(created.description, 'Trae postre');
    expect(created.dates.startsAt, _nextMonth(15, 20).toUtc());
    // The default length: two hours.
    expect(created.dates.endsAt, _nextMonth(15, 22).toUtc());
    expect(created.place, const Place(name: 'Casa de Ana'));
    expect(created.repeatedFrom, isNull);

    expect(find.text('Quedada creada'), findsOneWidget);
    expect(find.byType(EventFormScreen), findsNothing);
    expect(find.byType(EventDetailScreen), findsOneWidget);
    expect(currentLocation(tester).path, '/events/event-1');

    // Back goes to the home screen, which already lists the new event.
    await _tap(tester, find.byType(BackButton));
    expect(find.text('Cena'), findsOneWidget);
  });

  testWidgets('the end follows the start and keeps the length', (tester) async {
    await openForm(tester);

    await _pickNextMonth(tester, 'Elige cuándo empieza', 15);
    final now = DateTime.now();
    expect(find.text(formatEventDateTime(_nextMonth(15, 22), now)), findsOne);

    // Choose the start again, on another day: the picker suggests the time
    // that was chosen before.
    await _pickNextMonth(
      tester,
      formatEventDateTime(_nextMonth(15, 20), now),
      16,
      changeMonth: false,
    );

    expect(find.text(formatEventDateTime(_nextMonth(16, 20), now)), findsOne);
    expect(find.text(formatEventDateTime(_nextMonth(16, 22), now)), findsOne);
  });

  group('without an end time', () {
    const text = 'Sin hora de fin';
    const limit = 'La ubicación se podrá compartir hasta 9 horas';

    testWidgets('ends 8 hours after the start and does not show it', (
      tester,
    ) async {
      await openForm(tester);
      await tester.enterText(_title, 'Fiesta');
      await _pickNextMonth(tester, 'Elige cuándo empieza', 15);
      expect(find.text('Termina'), findsOneWidget);
      expect(find.textContaining(limit), findsNothing);

      await _tap(tester, find.text(text));
      expect(find.text('Termina'), findsNothing);
      expect(find.textContaining(limit), findsOneWidget);
      await _tap(tester, find.text('Crear quedada'));

      final start = _nextMonth(15, 20).toUtc();
      expect(events.created!.dates, (
        startsAt: start,
        endsAt: start.add(const Duration(hours: 8)),
        openEnded: true,
      ));
      expect(find.textContaining('· desde las 20:00'), findsOneWidget);
    });

    testWidgets('can be chosen before the start', (tester) async {
      await openForm(tester);
      await tester.enterText(_title, 'Fiesta');
      await _tap(tester, find.text(text));
      await _pickNextMonth(tester, 'Elige cuándo empieza', 15);
      await _tap(tester, find.text('Crear quedada'));

      final dates = events.created!.dates;
      expect(dates.openEnded, isTrue);
      expect(
        dates.endsAt!.difference(dates.startsAt!),
        const Duration(hours: 8),
      );
    });

    testWidgets('turning it off brings back the usual length', (tester) async {
      await openForm(tester);
      await tester.enterText(_title, 'Fiesta');
      await _pickNextMonth(tester, 'Elige cuándo empieza', 15);
      await _tap(tester, find.text(text));
      await _tap(tester, find.text(text));
      await _tap(tester, find.text('Crear quedada'));

      expect(events.created!.dates, (
        startsAt: _nextMonth(15, 20).toUtc(),
        endsAt: _nextMonth(15, 22).toUtc(),
        openEnded: false,
      ));
    });

    testWidgets('an event without a date has neither', (tester) async {
      await openForm(tester);
      await tester.enterText(_title, 'Fiesta');
      await _tap(tester, find.text(text));
      await _tap(tester, find.text('Fecha por decidir'));
      expect(find.text(text), findsNothing);
      await _tap(tester, find.text('Crear quedada'));

      expect(events.created!.dates, noDates);
    });
  });

  testWidgets('creates an event without a date', (tester) async {
    await openForm(tester);

    await tester.enterText(_title, 'Excursión');
    await _tap(tester, find.text('Fecha por decidir'));
    expect(find.text('Elige cuándo empieza'), findsNothing);
    await _tap(tester, find.text('Crear quedada'));

    expect(events.created!.dates, noDates);
    expect(events.created!.place, isNull);
  });

  testWidgets('shows every error before sending anything', (tester) async {
    await openForm(tester);

    await _tap(tester, find.text('Crear quedada'));

    expect(find.text('Ponle un título'), findsOneWidget);
    // Twice: the placeholder of the field and its error.
    expect(find.text('Elige cuándo empieza'), findsNWidgets(2));
    expect(events.created, isNull);
  });

  testWidgets('shows why the event could not be created', (tester) async {
    events.failure = EventFailure.network;
    await openForm(tester);

    await tester.enterText(_title, 'Cena');
    await _tap(tester, find.text('Fecha por decidir'));
    await _tap(tester, find.text('Crear quedada'));

    expect(
      find.text(eventFailureMessage(EventFailure.network)),
      findsOneWidget,
    );
    expect(find.byType(EventFormScreen), findsOneWidget);
  });

  group('place', () {
    testWidgets('the chosen place is shown with its map', (tester) async {
      await openForm(tester);

      await _writePlace(tester, 'Casa de Ana');

      expect(find.text('Casa de Ana'), findsOneWidget);
      // Only a name: nothing to show on a map.
      expect(find.byType(EventPlaceMap), findsNothing);
    });

    testWidgets('closing the picker keeps the place', (tester) async {
      await openForm(tester);
      await _writePlace(tester, 'Casa de Ana');

      await _tap(tester, find.text('Casa de Ana'));
      await tester.enterText(_placeName, 'Otro sitio');
      await _tap(tester, find.byType(CloseButton));

      expect(find.text('Casa de Ana'), findsOneWidget);
    });

    testWidgets('the place can be removed', (tester) async {
      await openForm(tester);
      await tester.enterText(_title, 'Cena');
      await _writePlace(tester, 'Casa de Ana');

      await _tap(tester, find.byTooltip('Quitar el lugar'));
      expect(find.text('Elige un lugar'), findsOneWidget);
      await _tap(tester, find.text('Fecha por decidir'));
      await _tap(tester, find.text('Crear quedada'));

      expect(events.created!.place, isNull);
    });
  });

  group('editing', () {
    late FakePollsRepository polls;

    setUp(() => polls = FakePollsRepository());

    Future<void> openEdit(WidgetTester tester) => pumpAppAt(
      tester,
      auth,
      events: events,
      polls: polls,
      location: '/events/event-1/edit',
    );

    testWidgets('saves the changes and goes back to the event', (tester) async {
      events.events = [testEvent()];
      events.members['event-1'] = [testMember()];
      await openEdit(tester);

      expect(find.text('Editar quedada'), findsOneWidget);
      await tester.enterText(_title, 'Cena de Navidad');
      await _tap(tester, find.text('Guardar cambios'));

      expect(events.updated!.id, 'event-1');
      // Only the title: what was not changed is not sent.
      expect(events.updated!.edit, const EventEdit(title: 'Cena de Navidad'));
      expect(find.byType(EventDetailScreen), findsOneWidget);
      expect(find.text('Cambios guardados'), findsOneWidget);
      expect(find.text('Cena de Navidad'), findsOneWidget);
    });

    testWidgets('keeps the coordinates of the place', (tester) async {
      events.events = [testEvent(place: _plazaMayor)];
      await openEdit(tester);

      // The place, with its map, as it was saved.
      expect(find.text('Plaza Mayor'), findsOneWidget);
      expect(find.byType(EventPlaceMap), findsOneWidget);
      await tester.enterText(_title, 'Cena de Navidad');
      await _tap(tester, find.text('Guardar cambios'));

      expect(events.updated!.edit.place, isNull);
      expect(events.events.single.place, _plazaMayor);
    });

    testWidgets('an event in the past can still be corrected', (tester) async {
      events.events = [testEvent(startsAt: DateTime.utc(2000))];
      await openEdit(tester);

      await tester.enterText(_title, 'Cena de Navidad');
      await _tap(tester, find.text('Guardar cambios'));

      expect(find.text('Esa fecha ya ha pasado'), findsNothing);
      expect(events.updated, isNotNull);
    });

    testWidgets('an event without an end time can be given one', (
      tester,
    ) async {
      final event = testEvent(openEnded: true);
      events.events = [event];
      await openEdit(tester);
      expect(find.text('Termina'), findsNothing);

      await _tap(tester, find.text('Sin hora de fin'));
      await _tap(tester, find.text('Guardar cambios'));

      expect(
        events.updated!.edit,
        EventEdit(
          dates: (
            startsAt: event.startsAt,
            endsAt: event.startsAt!.add(const Duration(hours: 2)),
            openEnded: false,
          ),
        ),
      );
    });

    testWidgets('the form follows an event that loses its end time', (
      tester,
    ) async {
      events.events = [testEvent()];
      await openEdit(tester);
      expect(find.text('Termina'), findsOneWidget);

      events.events = [testEvent(openEnded: true)];
      events.emit(const EventUpdated());
      await tester.pumpAndSettle();
      expect(find.text('Termina'), findsNothing);

      await tester.enterText(_title, 'Fiesta');
      await _tap(tester, find.text('Guardar cambios'));
      expect(events.updated!.edit, const EventEdit(title: 'Fiesta'));
    });

    testWidgets('only the organizer gets the form', (tester) async {
      events.events = [testEvent(organizerId: 'user-2')];
      await openEdit(tester);

      expect(find.byType(EventFormScreen), findsNothing);
      expect(
        find.text('Solo quien organiza la quedada puede editarla.'),
        findsOneWidget,
      );
    });

    group('with a poll', () {
      testWidgets('an open date poll locks the dates', (tester) async {
        events.events = [testEvent(undated: true)];
        polls.polls['event-1'] = [testDatePoll()];
        await openEdit(tester);

        expect(find.text('Fecha en votación'), findsOneWidget);
        expect(find.text('Se decidirá al cerrar la votación.'), findsOneWidget);
        expect(
          find.widgetWithText(SwitchListTile, 'Fecha por decidir'),
          findsNothing,
        );
        // The place is not being voted: it can still be chosen.
        expect(find.text('Elige un lugar'), findsOneWidget);
        await tester.enterText(_title, 'Cena de Navidad');
        await _tap(tester, find.text('Guardar cambios'));

        // Not the dates: the database would reject them.
        expect(events.updated!.edit, const EventEdit(title: 'Cena de Navidad'));
      });

      testWidgets('an open place poll locks the place', (tester) async {
        events.events = [testEvent()];
        polls.polls['event-1'] = [
          Poll(
            id: 'poll-2',
            eventId: 'event-1',
            kind: PollKind.place,
            closesAt: DateTime.utc(2099, 1, 10, 19),
            options: [
              for (final (i, name) in ['Casa de Ana', 'Bar Pepe'].indexed)
                PollOption(
                  id: 'option-$i',
                  position: i + 1,
                  choice: PlaceChoice(Place(name: name)),
                  votes: const [],
                ),
            ],
          ),
        ];
        await openEdit(tester);

        expect(find.text('Sitio en votación'), findsOneWidget);
        expect(find.text('Elige un lugar'), findsNothing);
        expect(
          find.widgetWithText(SwitchListTile, 'Fecha por decidir'),
          findsOneWidget,
        );
        await tester.enterText(_title, 'Cena de Navidad');
        await _tap(tester, find.text('Guardar cambios'));

        expect(events.updated!.edit.place, isNull);
      });

      testWidgets('a closed poll locks nothing', (tester) async {
        events.events = [testEvent()];
        polls.polls['event-1'] = [
          testDatePoll(closedAt: DateTime.utc(2099, 1, 10, 19)),
        ];
        await openEdit(tester);

        expect(find.text('Fecha en votación'), findsNothing);
        expect(
          find.widgetWithText(SwitchListTile, 'Fecha por decidir'),
          findsOneWidget,
        );
      });

      testWidgets('the form waits for the polls', (tester) async {
        events.events = [testEvent()];
        await pumpAppAt(tester, auth, events: events, polls: polls);
        polls.fetchPending = Completer();
        // Not settled: the progress indicator never stops.
        await goTo(tester, '/events/event-1/edit', settle: false);

        expect(find.byType(EventFormScreen), findsNothing);
        expect(find.byType(CircularProgressIndicator), findsOneWidget);
        expect(
          find.text('Solo quien organiza la quedada puede editarla.'),
          findsNothing,
        );

        polls.fetchPending!.complete();
        await tester.pumpAndSettle();
        expect(find.byType(EventFormScreen), findsOneWidget);
      });

      testWidgets('polls that fail to load can be retried', (tester) async {
        events.events = [testEvent()];
        polls.failure = PollFailure.network;
        await openEdit(tester);

        expect(find.text('No hemos podido cargar la quedada.'), findsOneWidget);
        polls.failure = null;
        await _tap(tester, find.text('Reintentar'));

        expect(find.byType(EventFormScreen), findsOneWidget);
      });

      /// What the job does when the date poll closes: it closes the poll
      /// and gives the event the date of the winner, 15 January 2099. Each
      /// one comes with its own notice and its own reload, in any order.
      Future<void> closeDatePoll(
        WidgetTester tester, {
        required bool eventFirst,
      }) async {
        polls.polls['event-1'] = [
          testDatePoll(
            closedAt: DateTime.utc(2099, 1, 10, 19),
            winningOptionId: 'poll-1-option-1',
          ),
        ];
        events.events = [testEvent()];
        if (eventFirst) {
          events.emit(const EventUpdated());
          await tester.pumpAndSettle();
          polls.emit(const PollsChanged());
        } else {
          polls.emit(const PollsChanged());
          await tester.pumpAndSettle();
          events.emit(const EventUpdated());
        }
        await tester.pumpAndSettle();
      }

      for (final eventFirst in [false, true]) {
        testWidgets('a poll that closes meanwhile keeps its date '
            '(${eventFirst ? 'event' : 'poll'} loaded first)', (tester) async {
          events.events = [testEvent(undated: true)];
          polls.polls['event-1'] = [testDatePoll()];
          await openEdit(tester);
          await tester.enterText(_description, 'Trae postre');

          await closeDatePoll(tester, eventFirst: eventFirst);

          // The form shows the winner, and what was written stays.
          expect(find.text('Fecha en votación'), findsNothing);
          expect(
            tester
                .widget<SwitchListTile>(
                  find.widgetWithText(SwitchListTile, 'Fecha por decidir'),
                )
                .value,
            isFalse,
          );
          expect(find.textContaining('15 ene 2099'), findsNWidgets(2));
          expect(find.text('Trae postre'), findsOneWidget);

          await _tap(tester, find.text('Guardar cambios'));

          expect(
            events.updated!.edit,
            const EventEdit(description: 'Trae postre'),
          );
          expect(events.events.single.startsAt, testEvent().startsAt);
        });
      }

      testWidgets('dates changed before a poll locks them are not sent', (
        tester,
      ) async {
        events.events = [testEvent()];
        await openEdit(tester);
        await _tap(tester, find.text('Fecha por decidir'));

        // The organizer opens a date poll from another device meanwhile.
        // (The event must lack the date for that: here it is only about
        // the form, which locks what an open poll decides.)
        polls.polls['event-1'] = [testDatePoll()];
        polls.emit(const PollsChanged());
        await tester.pumpAndSettle();
        expect(find.text('Fecha en votación'), findsOneWidget);
        await tester.enterText(_title, 'Cena de Navidad');
        await _tap(tester, find.text('Guardar cambios'));

        // The database would reject the dates while the poll is open.
        expect(events.updated!.edit, const EventEdit(title: 'Cena de Navidad'));
      });

      testWidgets('a place poll that closes meanwhile keeps its place', (
        tester,
      ) async {
        events.events = [testEvent()];
        polls.polls['event-1'] = [
          Poll(
            id: 'poll-2',
            eventId: 'event-1',
            kind: PollKind.place,
            closesAt: DateTime.utc(2099, 1, 10, 19),
            options: const [],
          ),
        ];
        await openEdit(tester);
        expect(find.text('Sitio en votación'), findsOneWidget);

        polls.polls['event-1'] = [
          Poll(
            id: 'poll-2',
            eventId: 'event-1',
            kind: PollKind.place,
            closesAt: DateTime.utc(2099, 1, 10, 19),
            closedAt: DateTime.utc(2099, 1, 10, 19),
            options: const [],
          ),
        ];
        events.events = [testEvent(place: _plazaMayor)];
        polls.emit(const PollsChanged());
        events.emit(const EventUpdated());
        await tester.pumpAndSettle();

        expect(find.text('Plaza Mayor'), findsOneWidget);
        await tester.enterText(_title, 'Cena de Navidad');
        await _tap(tester, find.text('Guardar cambios'));

        expect(events.updated!.edit, const EventEdit(title: 'Cena de Navidad'));
        expect(events.events.single.place, _plazaMayor);
      });
    });

    group('sends only what changed', () {
      testWidgets('only the description', (tester) async {
        events.events = [testEvent(place: _plazaMayor)];
        await openEdit(tester);

        await tester.enterText(_description, 'Trae postre');
        await _tap(tester, find.text('Guardar cambios'));

        expect(
          events.updated!.edit,
          const EventEdit(description: 'Trae postre'),
        );
      });

      testWidgets('nothing: no request, and back to the event', (tester) async {
        events.events = [testEvent()];
        await openEdit(tester);

        // Spaces around the title change nothing: the database trims it.
        await tester.enterText(_title, '  Cena ');
        await _tap(tester, find.text('Guardar cambios'));

        expect(events.updated, isNull);
        expect(find.text('Sin cambios'), findsOneWidget);
        expect(find.byType(EventDetailScreen), findsOneWidget);
      });

      testWidgets('removing the dates sends them empty', (tester) async {
        events.events = [testEvent()];
        await openEdit(tester);

        await _tap(tester, find.text('Fecha por decidir'));
        await _tap(tester, find.text('Guardar cambios'));

        expect(events.updated!.edit, const EventEdit(dates: noDates));
      });

      testWidgets('removing the place sends it empty', (tester) async {
        events.events = [testEvent(place: _plazaMayor)];
        await openEdit(tester);

        await _tap(tester, find.byTooltip('Quitar el lugar'));
        await _tap(tester, find.text('Guardar cambios'));

        expect(events.updated!.edit, const EventEdit(place: (value: null)));
      });

      testWidgets('dates the user changed do not follow the event', (
        tester,
      ) async {
        events.events = [testEvent()];
        await openEdit(tester);
        await _tap(tester, find.text('Fecha por decidir'));

        // Someone else changes the date meanwhile.
        events.events = [testEvent(startsAt: DateTime.utc(2099, 2, 1, 19))];
        events.emit(const EventUpdated());
        await tester.pumpAndSettle();

        expect(
          tester
              .widget<SwitchListTile>(
                find.widgetWithText(SwitchListTile, 'Fecha por decidir'),
              )
              .value,
          isTrue,
        );
        await _tap(tester, find.text('Guardar cambios'));

        expect(events.updated!.edit, const EventEdit(dates: noDates));
      });
    });
  });

  group('repeating', () {
    // Three days ago at 20:00: the next one is in four days, whatever day the
    // tests run, and the form accepts it.
    final now = DateTime.now();
    final lastTime = DateTime(now.year, now.month, now.day - 3, 20);

    testWidgets('the menu opens the form with the event of last time', (
      tester,
    ) async {
      events.events = [
        testEvent(startsAt: lastTime.toUtc(), place: _plazaMayor),
      ];
      await pumpAppAt(
        tester,
        auth,
        events: events,
        location: '/events/event-1',
      );
      await _tap(tester, find.byTooltip('Más opciones'));
      await _tap(tester, find.text('Repetir quedada'));

      expect(currentLocation(tester).path, '/events/new');
      expect(currentLocation(tester).queryParameters, {'repeat': 'event-1'});
      // The title of the screen and the one of the event, in its field.
      expect(find.text('Repetir quedada'), findsOneWidget);
      expect(find.widgetWithText(TextFormField, 'Cena'), findsOneWidget);

      await _tap(tester, find.text('Crear quedada'));
      final created = events.created!;
      expect(created.repeatedFrom, 'event-1');
      expect(created.title, 'Cena');
      expect(created.place, _plazaMayor);
      final next = DateTime(now.year, now.month, now.day + 4, 20);
      expect(created.dates.startsAt, next.toUtc());
      expect(created.dates.endsAt, next.add(const Duration(hours: 2)).toUtc());
      expect(
        find.text('Quedada creada. Avisaremos a los de la última vez.'),
        findsOneWidget,
      );
    });

    testWidgets('only its organizer can repeat it', (tester) async {
      events.events = [testEvent(organizerId: 'user-2')];
      await pumpAppAt(
        tester,
        auth,
        events: events,
        location: '/events/new?repeat=event-1',
      );

      expect(
        find.text('Solo quien organiza la quedada puede repetirla.'),
        findsOneWidget,
      );
      expect(find.byType(EventFormScreen), findsNothing);
    });
  });
}
