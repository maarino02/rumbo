import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/features/auth/domain/auth_user.dart';
import 'package:rumbo/features/chat/domain/chat_unread.dart';
import 'package:rumbo/features/events/domain/event_failure.dart';

import '../../../helpers/fake_auth_repository.dart';
import '../../../helpers/fake_chat_reads_repository.dart';
import '../../../helpers/fake_events_repository.dart';

void main() {
  late FakeAuthRepository auth;
  late FakeEventsRepository events;
  late FakeChatReadsRepository reads;

  setUp(() {
    auth = FakeAuthRepository(user: testUser);
    events = FakeEventsRepository();
    reads = FakeChatReadsRepository();
  });
  tearDown(() => auth.close());

  Future<void> openHome(WidgetTester tester) =>
      pumpAppAt(tester, auth, events: events, chatReads: reads);

  testWidgets('shows the events in their sections', (tester) async {
    // Dates far from today, so the test does not depend on when it runs.
    events.events = [
      testEvent(id: '1', title: 'Cena'),
      testEvent(id: '2', title: 'Excursión', undated: true),
      testEvent(id: '3', title: 'Cine', startsAt: DateTime.utc(2000)),
    ];
    await openHome(tester);

    for (final text in ['Próximas', 'Pasadas', 'Cena', 'Excursión', 'Cine']) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    // Twice: the header of the section and the date of the undated event.
    expect(find.text('Fecha por decidir'), findsNWidgets(2));

    // In this order on screen: each header above its event. `.first` is the
    // header, the highest of the two texts.
    final order = [
      'Próximas',
      'Cena',
      'Fecha por decidir',
      'Excursión',
      'Pasadas',
      'Cine',
    ];
    final tops = [
      for (final text in order) tester.getTopLeft(find.text(text).first).dy,
    ];
    expect(tops, orderedEquals([...tops]..sort()));
  });

  testWidgets('an event without an end time shows only its start', (
    tester,
  ) async {
    events.events = [testEvent(openEnded: true)];
    await openHome(tester);

    expect(find.textContaining('· desde las '), findsOneWidget);
  });

  testWidgets('cancelled events are apart, and marked once they are past', (
    tester,
  ) async {
    final cancelledAt = DateTime.utc(2000);
    events.events = [
      testEvent(id: '1', title: 'Cena'),
      testEvent(id: '2', title: 'Playa', cancelledAt: cancelledAt),
      testEvent(
        id: '3',
        title: 'Cine',
        startsAt: DateTime.utc(2000),
        cancelledAt: cancelledAt,
      ),
    ];
    await openHome(tester);

    final tops = [
      for (final text in ['Cena', 'Canceladas', 'Playa', 'Pasadas', 'Cine'])
        tester.getTopLeft(find.text(text)).dy,
    ];
    expect(tops, orderedEquals([...tops]..sort()));
    for (final title in ['Playa', 'Cine']) {
      expect(
        find.descendant(
          of: find.widgetWithText(ListTile, title),
          matching: find.text('Cancelada'),
        ),
        findsOneWidget,
      );
    }
    expect(find.text('Cancelada'), findsNWidgets(2));
  });

  testWidgets('leaves out empty sections', (tester) async {
    events.events = [testEvent()];
    await openHome(tester);

    expect(find.text('Próximas'), findsOneWidget);
    expect(find.text('Fecha por decidir'), findsNothing);
    expect(find.text('Pasadas'), findsNothing);
  });

  testWidgets('shows the date, or that it is still being decided', (
    tester,
  ) async {
    events.events = [testEvent(), testEvent(id: '2', undated: true)];
    await openHome(tester);

    // 2099-01-15 is a Thursday. The time depends on the time zone, so only
    // the day is checked.
    expect(find.textContaining('jue, 15 ene 2099'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(ListTile),
        matching: find.text('Fecha por decidir'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('marks the events the user organizes', (tester) async {
    events.events = [
      testEvent(id: '1', title: 'Mía'),
      testEvent(id: '2', title: 'De Luis', organizerId: 'user-2'),
    ];
    await openHome(tester);

    expect(find.text('Organizas tú'), findsOneWidget);
    expect(
      find.descendant(
        of: find.widgetWithText(ListTile, 'Mía'),
        matching: find.text('Organizas tú'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('shows the unread messages of each chat, grey when muted', (
    tester,
  ) async {
    events.events = [
      testEvent(id: '1', title: 'Cena'),
      testEvent(id: '2', title: 'Cine', organizerId: 'user-2'),
      testEvent(id: '3', title: 'Bolos', organizerId: 'user-2'),
    ];
    reads.counts.addAll({
      '1': const ChatUnread(unread: 3, muted: false),
      '2': const ChatUnread(unread: 100, muted: true),
      '3': const ChatUnread(unread: 0, muted: false),
    });
    await openHome(tester);

    // ListTile merges what it holds into one label for screen readers.
    expect(
      find.bySemanticsLabel(
        RegExp(r'^Cena\n.*3 mensajes sin leer$', dotAll: true),
      ),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(
        RegExp(
          r'^Cine\n.*99\+ mensajes sin leer, chat silenciado$',
          dotAll: true,
        ),
      ),
      findsOneWidget,
    );
    // The organizer's label is still there, next to the number.
    expect(find.text('Organizas tú'), findsOneWidget);
    expect(find.byType(Badge), findsNWidgets(2));
    final muted = tester.widget<Badge>(
      find.ancestor(of: find.text('99+'), matching: find.byType(Badge)),
    );
    expect(
      muted.backgroundColor,
      Theme.of(tester.element(find.text('99+'))).colorScheme.outline,
    );
  });

  testWidgets('says so when there are no events', (tester) async {
    await openHome(tester);

    expect(find.text('Aún no tienes quedadas'), findsOneWidget);
  });

  testWidgets('offers to retry when the events do not load', (tester) async {
    events.failure = EventFailure.network;
    await openHome(tester);

    expect(find.text('No hemos podido cargar tus quedadas.'), findsOneWidget);

    events
      ..failure = null
      ..events = [testEvent()];
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();

    expect(find.text('Cena'), findsOneWidget);
  });

  testWidgets('pulling down fetches the events again', (tester) async {
    await openHome(tester);
    expect(find.text('Aún no tienes quedadas'), findsOneWidget);

    events.events = [testEvent()];
    await tester.fling(
      find.text('Aún no tienes quedadas'),
      const Offset(0, 300),
      1000,
    );
    await tester.pumpAndSettle();

    expect(events.fetches, 2);
    expect(find.text('Cena'), findsOneWidget);
    // And the unread messages, which are not in real time either.
    expect(reads.calls.where((call) => call == 'counts'), hasLength(2));
  });

  testWidgets('fetches the events of the new user after a sign-in', (
    tester,
  ) async {
    events.events = [testEvent(title: 'De Ana')];
    await openHome(tester);
    expect(find.text('De Ana'), findsOneWidget);

    // Another user signs in on the same device.
    events.events = [testEvent(title: 'De Luis')];
    auth.emit(const AuthUser(id: 'user-2', email: 'luis@example.com'));
    await tester.pumpAndSettle();

    expect(find.text('De Ana'), findsNothing);
    expect(find.text('De Luis'), findsOneWidget);
  });
}
