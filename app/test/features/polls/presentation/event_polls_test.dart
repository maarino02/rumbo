import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/core/clock_provider.dart';
import 'package:rumbo/features/events/domain/event_change.dart';
import 'package:rumbo/features/events/domain/member_role.dart';
import 'package:rumbo/features/places/domain/place.dart';
import 'package:rumbo/features/polls/domain/poll.dart';
import 'package:rumbo/features/polls/domain/poll_choice.dart';
import 'package:rumbo/features/polls/domain/poll_failure.dart';
import 'package:rumbo/features/polls/domain/poll_kind.dart';
import 'package:rumbo/features/polls/domain/polls_change.dart';
import 'package:rumbo/features/polls/presentation/poll_failure_message.dart';
import 'package:rumbo/features/polls/presentation/poll_providers.dart';
import 'package:rumbo/features/profile/domain/profile.dart';

import '../../../helpers/fake_auth_repository.dart';
import '../../../helpers/fake_events_repository.dart';
import '../../../helpers/fake_polls_repository.dart';

final _luis = Profile(
  id: 'user-2',
  displayName: 'Luis',
  updatedAt: DateTime.utc(2026, 12, 2),
);

/// The checkbox of the option whose text contains [text].
Finder _option(String text) => find.ancestor(
  of: find.textContaining(text),
  matching: find.byType(CheckboxListTile),
);

bool? _checked(WidgetTester tester, String text) =>
    tester.widget<CheckboxListTile>(_option(text)).value;

bool _enabled(WidgetTester tester, String text) =>
    tester.widget<CheckboxListTile>(_option(text)).onChanged != null;

void main() {
  late FakeAuthRepository auth;
  late FakeEventsRepository events;
  late FakePollsRepository polls;

  setUp(() {
    auth = FakeAuthRepository(user: testUser);
    // Without a date: the poll is deciding it.
    events = FakeEventsRepository([testEvent(undated: true)]);
    events.members['event-1'] = [
      testMember(),
      testMember(
        id: 'member-2',
        profile: _luis,
        role: MemberRole.attendee,
        rsvp: null,
      ),
    ];
    polls = FakePollsRepository();
    polls.polls['event-1'] = [testDatePoll()];
  });
  tearDown(() => auth.close());

  Future<void> openEvent(
    WidgetTester tester, {
    DateTime Function()? clock,
  }) async {
    // Tall enough for the whole detail: the list only builds what it shows.
    tester.view.physicalSize = const Size(1080, 3200);
    addTearDown(tester.view.resetPhysicalSize);
    await pumpAppAt(
      tester,
      auth,
      events: events,
      polls: polls,
      location: '/events/event-1',
      overrides: [if (clock != null) clockProvider.overrideWithValue(clock)],
    );
  }

  testWidgets('shows the options, their votes and mine', (tester) async {
    await openEvent(tester);

    expect(find.text('Votaciones'), findsOneWidget);
    expect(find.text('¿Qué día quedamos?'), findsOneWidget);
    expect(find.textContaining('Cierra el '), findsOneWidget);
    // 2099-01-15 is a Thursday and 2099-01-16 a Friday.
    expect(_option('jue, 15 ene 2099'), findsOneWidget);
    expect(_option('vie, 16 ene 2099'), findsOneWidget);
    expect(find.text('1 voto'), findsOneWidget);
    expect(find.text('0 votos'), findsOneWidget);
    // Luis voted the first one, Ana (the user) none.
    expect(_checked(tester, 'jue, 15 ene'), isFalse);
    expect(
      find.descendant(of: _option('jue, 15 ene'), matching: find.text('L')),
      findsOneWidget,
    );
  });

  testWidgets('a date without an end time shows only its start', (
    tester,
  ) async {
    polls.polls['event-1'] = [
      Poll(
        id: 'poll-1',
        eventId: 'event-1',
        kind: PollKind.date,
        closesAt: DateTime.utc(2099, 1, 10, 19),
        options: [
          PollOption(
            id: 'option-1',
            position: 1,
            choice: DateChoice(
              startsAt: DateTime.utc(2099, 1, 15, 19),
              endsAt: DateTime.utc(2099, 1, 16, 3),
              openEnded: true,
            ),
            votes: const [],
          ),
        ],
      ),
    ];
    await openEvent(tester);

    expect(_option('· desde las '), findsOneWidget);
  });

  testWidgets('the header says the date is being voted', (tester) async {
    await openEvent(tester);

    expect(find.text('Fecha en votación'), findsOneWidget);
    expect(find.text('Fecha por decidir'), findsNothing);
  });

  testWidgets('the header says the place is being voted', (tester) async {
    polls.polls['event-1'] = [
      Poll(
        id: 'poll-2',
        eventId: 'event-1',
        kind: PollKind.place,
        closesAt: DateTime.utc(2099, 1, 10, 19),
        options: [
          PollOption(
            id: 'option-1',
            position: 1,
            choice: const PlaceChoice(
              Place(latitude: 40.4155, longitude: -3.7074),
            ),
            votes: const [],
          ),
          PollOption(
            id: 'option-2',
            position: 2,
            choice: const PlaceChoice(Place(name: 'Casa de Ana')),
            votes: const [],
          ),
        ],
      ),
    ];
    await openEvent(tester);

    expect(find.text('Sitio en votación'), findsOneWidget);
    expect(find.text('¿Dónde quedamos?'), findsOneWidget);
    // A point without a name, with its pin; a name alone has none.
    expect(_option('Punto en el mapa'), findsOneWidget);
    // The tile merges the labels of its children into one.
    expect(
      find.bySemanticsLabel(RegExp('Con punto en el mapa')),
      findsOneWidget,
    );
    expect(_option('Casa de Ana'), findsOneWidget);
  });

  testWidgets('voting and taking it back update the count', (tester) async {
    await openEvent(tester);

    await tester.tap(_option('vie, 16 ene'));
    await tester.pumpAndSettle();

    expect(_checked(tester, 'vie, 16 ene'), isTrue);
    expect(find.text('1 voto'), findsNWidgets(2));

    await tester.tap(_option('vie, 16 ene'));
    await tester.pumpAndSettle();

    expect(_checked(tester, 'vie, 16 ene'), isFalse);
    expect(find.text('0 votos'), findsOneWidget);
    expect(polls.polls['event-1']!.single.options.last.votes, isEmpty);
  });

  testWidgets('only the option being saved is disabled', (tester) async {
    polls.pending = Completer();
    await openEvent(tester);

    await tester.tap(_option('vie, 16 ene'));
    await tester.pump();

    expect(_enabled(tester, 'vie, 16 ene'), isFalse);
    expect(_enabled(tester, 'jue, 15 ene'), isTrue);

    polls.pending!.complete();
    await tester.pumpAndSettle();

    expect(_enabled(tester, 'vie, 16 ene'), isTrue);
    expect(_checked(tester, 'vie, 16 ene'), isTrue);
  });

  testWidgets('a poll closed meanwhile shows why and loads again', (
    tester,
  ) async {
    await openEvent(tester);
    final fetches = polls.fetches;
    polls.failure = PollFailure.closed;

    await tester.tap(_option('vie, 16 ene'));
    await tester.pumpAndSettle();

    expect(find.text(pollFailureMessage(PollFailure.closed)), findsOneWidget);
    expect(_checked(tester, 'vie, 16 ene'), isFalse);
    expect(polls.fetches, greaterThan(fetches));
  });

  testWidgets('a closed poll shows the winner and takes no votes', (
    tester,
  ) async {
    events.events = [testEvent()];
    polls.polls['event-1'] = [
      testDatePoll(
        closedAt: DateTime.utc(2099, 1, 10, 19),
        winningOptionId: 'poll-1-option-1',
      ),
    ];
    await openEvent(tester);

    expect(find.text('Cerrada'), findsOneWidget);
    expect(find.byType(CheckboxListTile), findsNothing);
    expect(find.text('Ganadora · 1 voto'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
    // The event has its date: no "en votación".
    expect(find.text('Fecha en votación'), findsNothing);
  });

  testWidgets('a closed poll without votes says so', (tester) async {
    polls.polls['event-1'] = [
      testDatePoll(closedAt: DateTime.utc(2099, 1, 10, 19), firstVotes: []),
    ];
    await openEvent(tester);

    expect(
      find.text('Nadie votó: la quedada sigue sin fecha.'),
      findsOneWidget,
    );
    expect(find.text('Fecha por decidir'), findsOneWidget);
  });

  testWidgets('open polls go before closed ones', (tester) async {
    polls.polls['event-1'] = [
      testDatePoll(id: 'old', closedAt: DateTime.utc(2099, 1, 1)),
      testDatePoll(id: 'new'),
    ];
    await openEvent(tester);

    final statuses = tester
        .widgetList<Text>(
          find.byWidgetPredicate(
            (w) =>
                w is Text &&
                (w.data == 'Cerrada' || (w.data ?? '').startsWith('Cierra')),
          ),
        )
        .map((text) => text.data);
    expect(statuses.first, startsWith('Cierra el '));
    expect(statuses.last, 'Cerrada');
  });

  testWidgets('without polls there is no section', (tester) async {
    polls.polls.clear();
    await openEvent(tester);

    expect(find.text('Votaciones'), findsNothing);
    expect(find.text('Fecha por decidir'), findsOneWidget);
  });

  testWidgets('when its time comes, the poll stops taking votes', (
    tester,
  ) async {
    final closesAt = DateTime.utc(2099, 1, 10, 19);
    var now = closesAt.subtract(const Duration(minutes: 1));
    polls.polls['event-1'] = [testDatePoll(closesAt: closesAt)];
    await openEvent(tester, clock: () => now);

    expect(_enabled(tester, 'vie, 16 ene'), isTrue);

    now = closesAt;
    // The timer of the card fires at the closing time.
    await tester.pump(const Duration(minutes: 1));

    expect(_enabled(tester, 'vie, 16 ene'), isFalse);
    expect(find.text('Cerrando…'), findsOneWidget);
    // Still deciding until the job closes it.
    expect(find.text('Fecha en votación'), findsOneWidget);
  });

  group('proposing a poll', () {
    testWidgets('the organizer proposes what the event lacks', (tester) async {
      polls.polls.clear();
      await openEvent(tester);

      expect(find.text('Sitio por decidir'), findsOneWidget);
      expect(find.text('Proponer sitios'), findsOneWidget);
      await tester.tap(find.text('Proponer fechas'));
      await tester.pumpAndSettle();

      expect(currentLocation(tester).path, '/events/event-1/polls/new');
      expect(currentLocation(tester).queryParameters, {'kind': 'date'});
      // A sub-route of the event: back goes to it.
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(currentLocation(tester).path, '/events/event-1');
    });

    testWidgets('not while a poll of that kind is open', (tester) async {
      await openEvent(tester);

      expect(find.text('Proponer fechas'), findsNothing);
      expect(find.text('Proponer sitios'), findsOneWidget);
    });

    testWidgets('not what the event already has', (tester) async {
      polls.polls.clear();
      events.events = [testEvent(place: const Place(name: 'Casa de Ana'))];
      await openEvent(tester);

      expect(find.text('Proponer fechas'), findsNothing);
      expect(find.text('Proponer sitios'), findsNothing);
    });

    testWidgets('an attendee cannot propose', (tester) async {
      polls.polls.clear();
      events.events = [testEvent(undated: true, organizerId: 'user-2')];
      await openEvent(tester);

      expect(find.text('Fecha por decidir'), findsOneWidget);
      expect(find.text('Proponer fechas'), findsNothing);
      expect(find.text('Proponer sitios'), findsNothing);
    });
  });

  group('the menu of a poll', () {
    /// Opens the ⋮ menu of the only poll and taps [label].
    Future<void> choose(WidgetTester tester, String label) async {
      await tester.tap(find.byTooltip('Opciones de la votación'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    testWidgets('only the organizer has it', (tester) async {
      events.events = [testEvent(undated: true, organizerId: 'user-2')];
      await openEvent(tester);

      expect(find.byTooltip('Opciones de la votación'), findsNothing);
    });

    testWidgets('closing applies the result to the event', (tester) async {
      await openEvent(tester);

      await choose(tester, 'Cerrar ahora');
      expect(find.text('¿Cerrar la votación ahora?'), findsOneWidget);
      // What the database does when it closes the poll: the event gets the
      // date of the winner.
      events.events = [testEvent()];
      await tester.tap(find.text('Cerrar'));
      await tester.pumpAndSettle();

      expect(polls.closed, ['poll-1']);
      expect(find.text('Votación cerrada'), findsOneWidget);
      expect(find.text('Cerrada'), findsOneWidget);
      expect(find.text('Ganadora · 1 voto'), findsOneWidget);
      // The event was fetched again: the header shows its date. Without
      // fetching it, it would say "por decidir" (the poll no longer decides).
      // The text of the date alone proves nothing: the winner shows it too.
      expect(find.text('Fecha en votación'), findsNothing);
      expect(find.text('Fecha por decidir'), findsNothing);
      expect(find.textContaining('jue, 15 ene 2099 ·'), findsNWidgets(2));
    });

    testWidgets('a closed poll can be deleted but not closed', (tester) async {
      events.events = [testEvent()];
      polls.polls['event-1'] = [
        testDatePoll(
          closedAt: DateTime.utc(2099, 1, 10, 19),
          winningOptionId: 'poll-1-option-1',
        ),
      ];
      await openEvent(tester);

      await tester.tap(find.byTooltip('Opciones de la votación'));
      await tester.pumpAndSettle();

      expect(find.text('Cerrar ahora'), findsNothing);
      await tester.tap(find.text('Borrar votación'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Se perderán sus votos. La quedada conserva la fecha elegida.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('deleting removes the poll', (tester) async {
      await openEvent(tester);

      await choose(tester, 'Borrar votación');
      expect(find.text('Se perderán sus votos.'), findsOneWidget);
      await tester.tap(find.text('Borrar'));
      await tester.pumpAndSettle();

      expect(polls.deleted, ['poll-1']);
      expect(find.text('Votación borrada'), findsOneWidget);
      expect(find.text('¿Qué día quedamos?'), findsNothing);
      // Nothing deciding the date any more.
      expect(find.text('Proponer fechas'), findsOneWidget);
    });

    testWidgets('cancelling does nothing', (tester) async {
      await openEvent(tester);

      await choose(tester, 'Borrar votación');
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();

      expect(polls.deleted, isEmpty);
      expect(find.text('¿Qué día quedamos?'), findsOneWidget);
    });

    testWidgets('a poll deleted meanwhile is reported and reloaded', (
      tester,
    ) async {
      await openEvent(tester);
      final fetches = polls.fetches;
      polls.failure = PollFailure.notFound;

      await choose(tester, 'Cerrar ahora');
      await tester.tap(find.text('Cerrar'));
      await tester.pumpAndSettle();

      expect(
        find.text(pollFailureMessage(PollFailure.notFound)),
        findsOneWidget,
      );
      expect(polls.fetches, greaterThan(fetches));
    });
  });

  group('in real time', () {
    testWidgets('subscribes before loading', (tester) async {
      await openEvent(tester);

      expect(polls.calls, ['watch', 'fetch']);
      expect(polls.subscriptions, 1);
    });

    testWidgets('waits for the subscription to load', (tester) async {
      polls.autoSubscribe = false;
      await openEvent(tester);

      expect(polls.fetches, 0);
      expect(find.text('Votaciones'), findsNothing);

      polls.emit(const PollsSubscribed());
      await tester.pumpAndSettle();

      expect(polls.fetches, 1);
      expect(find.text('Votaciones'), findsOneWidget);
    });

    testWidgets('without a subscription, loads anyway after a while', (
      tester,
    ) async {
      polls.autoSubscribe = false;
      await openEvent(tester);
      await tester.pump(
        EventPollsNotifier.subscribeTimeout - const Duration(seconds: 1),
      );
      expect(polls.fetches, 0);

      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();

      expect(polls.fetches, 1);
      expect(find.text('Votaciones'), findsOneWidget);

      // A late confirmation may come after changes that were missed.
      polls.emit(const PollsSubscribed());
      await tester.pumpAndSettle();

      expect(polls.fetches, 2);
    });

    testWidgets('a vote of someone else appears', (tester) async {
      await openEvent(tester);

      polls.emit(
        const VoteAdded(
          optionId: 'poll-1-option-2',
          vote: PollVote(id: 'vote-9', userId: 'user-2'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('1 voto'), findsNWidgets(2));
      expect(
        find.descendant(of: _option('vie, 16 ene'), matching: find.text('L')),
        findsOneWidget,
      );
      // Merged, not loaded again.
      expect(polls.fetches, 1);
    });

    testWidgets('my own vote is not counted twice when its notice arrives', (
      tester,
    ) async {
      await openEvent(tester);
      await tester.tap(_option('vie, 16 ene'));
      await tester.pumpAndSettle();

      final mine = polls.polls['event-1']!.single.options.last.votes.single;
      polls.emit(VoteAdded(optionId: 'poll-1-option-2', vote: mine));
      await tester.pumpAndSettle();

      expect(find.text('1 voto'), findsNWidgets(2));
    });

    testWidgets('a vote taken back disappears', (tester) async {
      await openEvent(tester);

      polls.emit(const VoteRemoved('vote-1'));
      await tester.pumpAndSettle();

      expect(find.text('0 votos'), findsNWidgets(2));
    });

    testWidgets('deletes of other events change nothing', (tester) async {
      await openEvent(tester);

      polls
        ..emit(const VoteRemoved('vote-of-another-event'))
        ..emit(const PollRemoved('poll-of-another-event'));
      await tester.pumpAndSettle();

      expect(find.text('1 voto'), findsOneWidget);
      expect(find.text('¿Qué día quedamos?'), findsOneWidget);
      expect(polls.fetches, 1);
    });

    testWidgets('a deleted poll disappears', (tester) async {
      await openEvent(tester);

      polls.emit(const PollRemoved('poll-1'));
      await tester.pumpAndSettle();

      expect(find.text('Votaciones'), findsNothing);
    });

    testWidgets('a changed poll is loaded again, still showing the old one', (
      tester,
    ) async {
      await openEvent(tester);
      polls.fetchPending = Completer();

      polls.emit(const PollsChanged());
      await tester.pump();

      expect(polls.fetches, 2);
      // No loading state: the poll stays on screen meanwhile.
      expect(find.text('¿Qué día quedamos?'), findsOneWidget);

      polls.fetchPending!.complete();
      await tester.pumpAndSettle();
    });

    testWidgets('when the job closes it, "Cerrando…" becomes the winner', (
      tester,
    ) async {
      final closesAt = DateTime.utc(2099, 1, 10, 19);
      var now = closesAt.subtract(const Duration(minutes: 1));
      polls.polls['event-1'] = [testDatePoll(closesAt: closesAt)];
      await openEvent(tester, clock: () => now);
      now = closesAt;
      await tester.pump(const Duration(minutes: 1));
      expect(find.text('Cerrando…'), findsOneWidget);

      // The job closes it a moment later, and Realtime says so.
      polls.polls['event-1'] = [
        testDatePoll(
          closesAt: closesAt,
          closedAt: closesAt,
          winningOptionId: 'poll-1-option-1',
        ),
      ];
      polls.emit(const PollsChanged());
      await tester.pumpAndSettle();

      expect(find.text('Cerrando…'), findsNothing);
      expect(find.text('Ganadora · 1 voto'), findsOneWidget);
    });

    testWidgets('when the job closes it, the header gets the winning date', (
      tester,
    ) async {
      await openEvent(tester);
      expect(find.text('Fecha en votación'), findsOneWidget);

      // What the job does: it closes the poll and copies the date of the
      // winner to the event, and Realtime reports both.
      polls.polls['event-1'] = [
        testDatePoll(
          closedAt: DateTime.utc(2099, 1, 10, 19),
          winningOptionId: 'poll-1-option-1',
        ),
      ];
      events.events = [testEvent()];
      polls.emit(const PollsChanged());
      events.emit(const EventUpdated());
      await tester.pumpAndSettle();

      expect(find.text('Fecha en votación'), findsNothing);
      expect(find.text('Fecha por decidir'), findsNothing);
      // In the header and in the winner.
      expect(find.textContaining('jue, 15 ene 2099 ·'), findsNWidgets(2));
    });

    testWidgets('a vote that arrives during a load is applied after it', (
      tester,
    ) async {
      polls.fetchPending = Completer();
      await openEvent(tester);

      // The load returns the polls without it: it must come from the queue.
      polls.emit(
        const VoteAdded(
          optionId: 'poll-1-option-2',
          vote: PollVote(id: 'vote-9', userId: 'user-2'),
        ),
      );
      await tester.pump();
      polls.fetchPending!.complete();
      await tester.pumpAndSettle();

      expect(find.text('1 voto'), findsNWidgets(2));
      expect(polls.fetches, 1);
    });

    testWidgets('reloads asked during a load cost one more request', (
      tester,
    ) async {
      polls.fetchPending = Completer();
      await openEvent(tester);

      polls
        ..emit(const PollsChanged())
        ..emit(const PollsChanged());
      await tester.pump();
      polls.fetchPending!.complete();
      await tester.pumpAndSettle();

      expect(polls.fetches, 2);
    });

    testWidgets('after a reconnection the polls are loaded again', (
      tester,
    ) async {
      await openEvent(tester);

      polls.emit(const PollsSubscribed());
      await tester.pumpAndSettle();

      expect(polls.fetches, 2);
    });

    testWidgets('a failed reload keeps the polls on screen', (tester) async {
      await openEvent(tester);
      polls.failure = PollFailure.network;

      polls.emit(const PollsChanged());
      await tester.pumpAndSettle();

      expect(find.text('¿Qué día quedamos?'), findsOneWidget);
      expect(find.text('No hemos podido cargar las votaciones.'), findsNothing);
    });

    testWidgets('pulling to refresh keeps the subscription', (tester) async {
      await openEvent(tester);

      await tester.fling(find.text('Votaciones'), const Offset(0, 400), 1000);
      await tester.pumpAndSettle();

      expect(polls.fetches, 2);
      expect(polls.calls, ['watch', 'fetch', 'fetch']);
    });

    testWidgets('leaving the event closes the subscription', (tester) async {
      await openEvent(tester);

      await goTo(tester, '/');

      expect(polls.calls.last, 'cancel');
      expect(polls.subscriptions, 0);
    });
  });
}
