import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/core/clock_provider.dart';
import 'package:rumbo/features/chat/domain/chat_change.dart';
import 'package:rumbo/features/chat/domain/chat_failure.dart';
import 'package:rumbo/features/chat/domain/chat_unread.dart';
import 'package:rumbo/features/chat/domain/message.dart';
import 'package:rumbo/features/events/domain/event_change.dart';
import 'package:rumbo/features/events/domain/event_failure.dart';
import 'package:rumbo/features/events/domain/member_role.dart';
import 'package:rumbo/features/events/domain/members_change.dart';
import 'package:rumbo/features/profile/domain/profile.dart';
import 'package:rumbo/features/profile/presentation/widgets/profile_avatar.dart';

import '../../../helpers/fake_auth_repository.dart';
import '../../../helpers/fake_chat_reads_repository.dart';
import '../../../helpers/fake_chat_repository.dart';
import '../../../helpers/fake_events_repository.dart';

void main() {
  late FakeAuthRepository auth;
  late FakeEventsRepository events;
  late FakeChatRepository chat;
  late FakeChatReadsRepository reads;

  final now = DateTime(2027, 1, 15, 21);

  Message message(
    int id,
    String body, {
    String userId = 'user-2',
    DateTime? at,
  }) => Message(id: id, userId: userId, body: body, createdAt: at ?? now);

  setUp(() {
    auth = FakeAuthRepository(user: testUser);
    events = FakeEventsRepository([testEvent()]);
    events.members['event-1'] = [
      testMember(),
      testMember(
        id: 'member-2',
        profile: Profile(
          id: 'user-2',
          displayName: 'Luis',
          updatedAt: DateTime.utc(2026),
        ),
        role: MemberRole.attendee,
      ),
    ];
    chat = FakeChatRepository();
    reads = FakeChatReadsRepository();
  });
  tearDown(() => auth.close());

  Future<void> open(WidgetTester tester, [String path = '/chat']) => pumpAppAt(
    tester,
    auth,
    events: events,
    chat: chat,
    chatReads: reads,
    location: '/events/event-1$path',
    overrides: [clockProvider.overrideWithValue(() => now)],
  );

  /// What a message says to a screen reader. The tests use it to find one:
  /// it has the author, the time and the text.
  Finder said(Pattern label) => find.bySemanticsLabel(label);

  double top(WidgetTester tester, String text) =>
      tester.getTopLeft(find.text(text)).dy;

  Finder sendButton() => find.widgetWithIcon(IconButton, Icons.send);

  bool canSend(WidgetTester tester) =>
      tester.widget<IconButton>(sendButton()).onPressed != null;

  Future<void> scrollUp(WidgetTester tester, [double by = 300]) async {
    await tester.drag(find.byType(ListView), Offset(0, by));
    await tester.pumpAndSettle();
  }

  group('the messages', () {
    testWidgets('go down in order, the user on the right', (tester) async {
      chat.messages.addAll([
        message(1, '¿Venís?'),
        message(2, 'Claro', userId: testUser.id),
      ]);
      await open(tester);

      expect(said('Luis, 21:00: ¿Venís?'), findsOneWidget);
      expect(said('Tú, 21:00: Claro'), findsOneWidget);
      expect(top(tester, '¿Venís?'), lessThan(top(tester, 'Claro')));
      final middle = tester.view.physicalSize.width / 2;
      expect(
        tester.getCenter(find.text('¿Venís?')).dx *
            tester.view.devicePixelRatio,
        lessThan(middle),
      );
      expect(
        tester.getCenter(find.text('Claro')).dx * tester.view.devicePixelRatio,
        greaterThan(middle),
      );
    });

    for (final brightness in Brightness.values) {
      testWidgets('can be read on their background (${brightness.name})', (
        tester,
      ) async {
        tester.platformDispatcher.platformBrightnessTestValue = brightness;
        addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
        chat.messages.addAll([
          message(1, '¿Venís?'),
          message(2, 'Claro', userId: testUser.id),
        ]);
        await open(tester);

        // The contrast the accessibility guidelines (WCAG AA) ask for.
        for (final text in ['¿Venís?', 'Claro']) {
          final color = tester.widget<Text>(find.text(text)).style!.color!;
          final background = tester
              .widget<Material>(
                find
                    .ancestor(
                      of: find.text(text),
                      matching: find.byType(Material),
                    )
                    .first,
              )
              .color!;
          final (a, b) = (
            color.computeLuminance(),
            background.computeLuminance(),
          );
          final contrast = a > b
              ? (a + 0.05) / (b + 0.05)
              : (b + 0.05) / (a + 0.05);
          expect(contrast, greaterThanOrEqualTo(4.5), reason: text);
        }
      });
    }

    testWidgets('show the author once in each group', (tester) async {
      chat.messages.addAll([
        message(1, 'Hola'),
        message(2, '¿Venís?'),
        message(3, 'Claro', userId: testUser.id),
        message(4, 'Genial'),
      ]);
      await open(tester);

      expect(find.text('Luis'), findsNWidgets(2));
      expect(find.byType(ProfileAvatar), findsNWidgets(2));
    });

    testWidgets('are separated by days', (tester) async {
      chat.messages.addAll([
        message(1, 'Uno', at: DateTime(2027, 1, 12, 20)),
        message(2, 'Dos', at: DateTime(2027, 1, 14, 23, 59)),
        message(3, 'Tres', at: DateTime(2027, 1, 15, 0, 1)),
        message(4, 'Cuatro'),
      ]);
      await open(tester);

      expect(find.text('mar, 12 ene'), findsOneWidget);
      expect(find.text('Ayer'), findsOneWidget);
      expect(find.text('Hoy'), findsOneWidget);
      expect(top(tester, 'Dos'), lessThan(top(tester, 'Hoy')));
      expect(top(tester, 'Hoy'), lessThan(top(tester, 'Tres')));
      // A new day starts a new group.
      expect(find.text('Luis'), findsNWidgets(3));
    });

    testWidgets('say when the author has left', (tester) async {
      chat.messages.add(message(1, 'Adiós', userId: 'user-9'));
      await open(tester);

      expect(find.text('Alguien que ya no está'), findsOneWidget);
    });

    testWidgets('without any, invite to write', (tester) async {
      await open(tester);

      expect(
        find.text('Aún no hay mensajes. Escribe el primero.'),
        findsOneWidget,
      );
    });

    testWidgets('appear and disappear in real time', (tester) async {
      chat.messages.add(message(1, 'Hola'));
      await open(tester);

      chat
        ..emit(MessageAdded(message(2, '¿Venís?')))
        ..emit(const MessageRemoved(1));
      await tester.pumpAndSettle();

      expect(find.text('¿Venís?'), findsOneWidget);
      expect(find.text('Hola'), findsNothing);
    });
  });

  group('older messages', () {
    setUp(() {
      chat.messages.addAll([
        for (var id = 1; id <= 80; id++) message(id, 'Mensaje $id'),
      ]);
    });

    testWidgets('load only when scrolling up to them', (tester) async {
      await open(tester);
      expect(chat.reads, ['latest']);

      await tester.scrollUntilVisible(
        find.text('Mensaje 1'),
        400,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      expect(chat.reads, ['latest', 'before 31']);
      expect(find.text('Hoy'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('if they fail, can be asked again', (tester) async {
      await open(tester);
      chat.failure = ChatFailure.network;
      final retry = find.text('No se han cargado más mensajes. Reintentar');
      await tester.scrollUntilVisible(
        retry,
        400,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('Mensaje 31'), findsOneWidget);

      chat.failure = null;
      await tester.tap(retry);
      await tester.pumpAndSettle();

      expect(find.text('Mensaje 30'), findsOneWidget);
      expect(retry, findsNothing);
    });

    testWidgets('load too when the rest does not fill the screen', (
      tester,
    ) async {
      await open(tester);

      for (var id = 80; id > 33; id--) {
        chat.messages.removeWhere((m) => m.id == id);
        chat.emit(MessageRemoved(id));
      }
      await tester.pumpAndSettle();

      expect(find.text('Mensaje 30'), findsOneWidget);
    });

    testWidgets('load page after page while they fit on the screen', (
      tester,
    ) async {
      tester.view
        ..physicalSize = const Size(800, 9000)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      chat.messages.addAll([
        for (var id = 81; id <= 130; id++) message(id, 'Mensaje $id'),
      ]);
      await open(tester);

      expect(chat.reads, ['latest', 'before 81', 'before 31']);
      expect(find.text('Mensaje 1'), findsOneWidget);
    });
  });

  group('what has been read', () {
    /// The ids marked as read, in order.
    List<String> marked() => [
      for (final call in reads.calls)
        if (call.startsWith('read ')) call,
    ];

    void lifecycle(WidgetTester tester, List<AppLifecycleState> states) {
      for (final state in states) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
    }

    testWidgets('opening the chat marks it up to the newest message', (
      tester,
    ) async {
      chat.messages.addAll([message(1, 'Hola'), message(2, '¿Venís?')]);
      await open(tester);
      expect(marked(), ['read event-1 2']);
    });

    testWidgets('a new message on screen is marked too', (tester) async {
      chat.messages.add(message(1, 'Hola'));
      await open(tester);
      chat.emit(MessageAdded(message(2, '¿Venís?')));
      await tester.pumpAndSettle();
      expect(marked(), ['read event-1 1', 'read event-1 2']);
    });

    testWidgets('with the app hidden, only when it comes back', (tester) async {
      chat.messages.add(message(1, 'Hola'));
      await open(tester);
      lifecycle(tester, [AppLifecycleState.inactive, AppLifecycleState.hidden]);
      // Also in the server: coming back loads the chat again.
      final second = message(2, '¿Venís?');
      chat
        ..messages.add(second)
        ..emit(MessageAdded(second));
      await tester.pumpAndSettle();
      expect(marked(), ['read event-1 1']);

      lifecycle(tester, [
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]);
      await tester.pumpAndSettle();
      expect(marked(), ['read event-1 1', 'read event-1 2']);
    });

    testWidgets('the ones waiting behind the button, once it is tapped', (
      tester,
    ) async {
      chat.messages.addAll([
        for (var id = 1; id <= 40; id++) message(id, 'Mensaje $id'),
      ]);
      await open(tester);
      await scrollUp(tester);
      chat.emit(MessageAdded(message(41, 'Nuevo')));
      await tester.pumpAndSettle();
      expect(marked(), ['read event-1 40']);

      await tester.tap(find.text('1 mensaje nuevo'));
      await tester.pumpAndSettle();
      expect(marked(), ['read event-1 40', 'read event-1 41']);
    });

    testWidgets('the chat can be muted and unmuted', (tester) async {
      await open(tester);
      await tester.tap(find.byTooltip('Silenciar chat'));
      await tester.pumpAndSettle();
      expect(reads.calls.last, 'mute event-1 true');
      expect(
        find.text('Chat silenciado. Seguirás recibiendo los demás avisos.'),
        findsOneWidget,
      );

      await tester.tap(find.byTooltip('Activar avisos del chat'));
      await tester.pumpAndSettle();
      expect(reads.calls.last, 'mute event-1 false');
      expect(find.text('Avisos del chat activados.'), findsOneWidget);
    });

    testWidgets('a failure to mute is reported and undone', (tester) async {
      await open(tester);
      reads.failure = ChatFailure.network;
      await tester.tap(find.byTooltip('Silenciar chat'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'No hay conexión con el servidor. Comprueba tu conexión a internet.',
        ),
        findsOneWidget,
      );
      expect(find.byTooltip('Silenciar chat'), findsOneWidget);
    });
  });

  group('while reading older messages', () {
    setUp(() {
      chat.messages.addAll([
        for (var id = 1; id <= 40; id++) message(id, 'Mensaje $id'),
      ]);
    });

    testWidgets('a new one does not move the list, and waits', (tester) async {
      await open(tester);
      await scrollUp(tester);
      final before = top(tester, 'Mensaje 32');

      chat.emit(MessageAdded(message(41, 'Nuevo')));
      await tester.pumpAndSettle();
      expect(find.text('1 mensaje nuevo'), findsOneWidget);
      chat.emit(MessageAdded(message(42, 'Otro')));
      await tester.pumpAndSettle();

      expect(find.text('2 mensajes nuevos'), findsOneWidget);
      expect(top(tester, 'Mensaje 32'), before);

      await tester.tap(find.text('2 mensajes nuevos'));
      await tester.pumpAndSettle();
      expect(find.text('Otro'), findsOneWidget);
      expect(find.textContaining('nuevos'), findsNothing);
    });

    testWidgets('going down by hand shows the ones waiting', (tester) async {
      await open(tester);
      await scrollUp(tester);
      chat.emit(MessageAdded(message(41, 'Nuevo')));
      await tester.pumpAndSettle();

      await scrollUp(tester, -400);

      expect(find.text('1 mensaje nuevo'), findsNothing);
      expect(find.text('Nuevo'), findsOneWidget);
    });

    testWidgets('sending one goes down to it', (tester) async {
      await open(tester);
      await scrollUp(tester);

      await tester.enterText(find.byType(TextField), 'Voy');
      await tester.pump();
      await tester.tap(sendButton());
      await tester.pumpAndSettle();

      expect(said(RegExp('Tú, .*: Voy')), findsOneWidget);
      expect(find.text('1 mensaje nuevo'), findsNothing);
    });
  });

  group('writing', () {
    testWidgets('sends the message and empties the field', (tester) async {
      await open(tester);
      expect(canSend(tester), isFalse);

      await tester.enterText(find.byType(TextField), '  ');
      await tester.pump();
      expect(canSend(tester), isFalse);

      await tester.enterText(find.byType(TextField), 'Llego tarde ');
      await tester.pump();
      await tester.tap(sendButton());
      await tester.pumpAndSettle();

      expect(chat.messages.single.body, 'Llego tarde');
      expect(find.text('Llego tarde'), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty,
      );
    });

    testWidgets('keeps the text and says why it was not sent', (tester) async {
      await open(tester);
      chat.failure = ChatFailure.tooMany;
      await tester.enterText(find.byType(TextField), 'Hola');
      await tester.pump();
      await tester.tap(sendButton());
      await tester.pumpAndSettle();

      const reason = 'Has enviado muchos mensajes seguidos. Espera un momento.';
      expect(find.text(reason), findsOneWidget);
      expect(find.widgetWithText(TextField, 'Hola'), findsOneWidget);

      chat.failure = null;
      await tester.tap(sendButton());
      await tester.pumpAndSettle();
      expect(find.text(reason), findsNothing);
      expect(chat.messages, hasLength(1));
    });

    testWidgets('sends once, and keeps what is written meanwhile', (
      tester,
    ) async {
      await open(tester);
      final pending = chat.sendPending = Completer();
      await tester.enterText(find.byType(TextField), 'Hola');
      await tester.pump();
      await tester.tap(sendButton());
      await tester.pump();
      expect(sendButton(), findsNothing);
      await tester.enterText(find.byType(TextField), 'Hola a todos');
      await tester.pump();

      pending.complete();
      await tester.pumpAndSettle();

      expect(chat.messages, hasLength(1));
      expect(find.widgetWithText(TextField, ' a todos'), findsOneWidget);
    });

    testWidgets('counts the characters close to the limit', (tester) async {
      await open(tester);

      await tester.enterText(find.byType(TextField), 'a' * 899);
      await tester.pump();
      expect(find.textContaining('/1000'), findsNothing);

      await tester.enterText(find.byType(TextField), 'a' * 1000);
      await tester.pump();
      expect(find.text('1000/1000'), findsOneWidget);
      expect(canSend(tester), isTrue);

      await tester.enterText(find.byType(TextField), 'a' * 1001);
      await tester.pump();
      expect(find.text('1001/1000'), findsOneWidget);
      expect(canSend(tester), isFalse);
    });

    testWidgets('on a computer, Enter sends and Shift + Enter does not', (
      tester,
    ) async {
      await open(tester);
      await tester.enterText(find.byType(TextField), 'Hola');

      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
      expect(chat.messages, isEmpty);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(chat.messages.single.body, 'Hola');
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets(
      'on a phone, Enter does not send',
      (tester) async {
        await open(tester);
        await tester.enterText(find.byType(TextField), 'Hola');

        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();

        expect(chat.messages, isEmpty);
      },
      variant: const TargetPlatformVariant({
        TargetPlatform.android,
        TargetPlatform.iOS,
      }),
    );
  });

  group('deleting', () {
    setUp(() {
      chat.messages.addAll([
        message(1, 'De Luis'),
        message(2, 'Mío', userId: testUser.id),
      ]);
    });

    testWidgets('a long press on their own message asks first', (tester) async {
      await open(tester);

      await tester.longPress(find.text('Mío'));
      await tester.pumpAndSettle();
      expect(find.text('¿Borrar el mensaje?'), findsOneWidget);
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(find.text('Mío'), findsOneWidget);

      await tester.longPress(find.text('Mío'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Borrar'));
      await tester.pumpAndSettle();

      expect(find.text('Mío'), findsNothing);
      expect(chat.messages.single.id, 1);
    });

    testWidgets('a right click does the same', (tester) async {
      await open(tester);

      await tester.tap(find.text('Mío'), buttons: kSecondaryButton);
      await tester.pumpAndSettle();

      expect(find.text('¿Borrar el mensaje?'), findsOneWidget);
    });

    testWidgets('the messages of others cannot be deleted', (tester) async {
      await open(tester);

      await tester.longPress(find.text('De Luis'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      await tester.tap(find.text('De Luis'), buttons: kSecondaryButton);
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('says why it could not', (tester) async {
      await open(tester);
      chat.failure = ChatFailure.network;

      await tester.longPress(find.text('Mío'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Borrar'));
      await tester.pumpAndSettle();

      expect(find.textContaining('No hay conexión'), findsOneWidget);
      expect(find.text('Mío'), findsOneWidget);
    });
  });

  group('the event', () {
    const gone = 'Esta quedada no existe o ya no tienes acceso.';

    testWidgets('removed from it, the user does not see an empty chat', (
      tester,
    ) async {
      chat.messages.add(message(1, 'Hola'));
      await open(tester);

      events.events = [];
      events.emitMembers(const MemberRemoved('member-1'));
      await tester.pumpAndSettle();

      expect(find.text(gone), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
    });

    testWidgets('deleted, it says so', (tester) async {
      await open(tester);

      events.emit(const EventDeleted());
      await tester.pumpAndSettle();

      expect(find.text(gone), findsOneWidget);
    });

    testWidgets('never theirs, neither', (tester) async {
      events.events = [];
      await open(tester);

      expect(find.text(gone), findsOneWidget);
    });

    testWidgets('if only the event fails, the chat still works', (
      tester,
    ) async {
      chat.messages.add(message(1, 'Hola'));
      events.failure = EventFailure.network;
      await open(tester);

      expect(find.text('Hola'), findsOneWidget);
    });
  });

  testWidgets('a chat that fails to load can be loaded again', (tester) async {
    chat
      ..messages.add(message(1, 'Hola'))
      ..failure = ChatFailure.network;
    await open(tester);
    expect(find.text('No hemos podido cargar el chat.'), findsOneWidget);

    chat.failure = null;
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();

    expect(find.text('Hola'), findsOneWidget);
  });

  group('the card in the event', () {
    testWidgets('shows the last message in one line and opens the chat', (
      tester,
    ) async {
      chat.messages.addAll([message(1, 'Hola'), message(2, 'Llego\n\ntarde')]);
      await open(tester, '');
      await tester.ensureVisible(find.text('Chat'));

      expect(find.text('Luis: Llego tarde'), findsOneWidget);
      expect(find.text('21:00'), findsOneWidget);

      chat.emit(MessageAdded(message(3, 'Vale', userId: testUser.id)));
      await tester.pumpAndSettle();
      expect(find.text('Tú: Vale'), findsOneWidget);

      await tester.tap(find.text('Chat'));
      await tester.pumpAndSettle();
      expect(currentLocation(tester).path, '/events/event-1/chat');
      expect(find.byType(TextField), findsOneWidget);
      // The same subscription and the same messages for both.
      expect(chat.subscriptions, 1);
      expect(chat.reads, ['latest']);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(currentLocation(tester).path, '/events/event-1');
    });

    testWidgets('shows how many are unread, in bold', (tester) async {
      chat.messages.addAll([message(1, 'Hola'), message(2, 'Llego tarde')]);
      reads.counts['event-1'] = const ChatUnread(unread: 2, muted: false);
      await open(tester, '');
      await tester.ensureVisible(find.text('Chat'));

      expect(find.text('2'), findsOneWidget);
      final summary = tester.widget<Text>(find.text('Luis: Llego tarde'));
      expect(summary.style?.fontWeight, FontWeight.bold);
    });

    testWidgets('a message of someone else loads the numbers again', (
      tester,
    ) async {
      chat.messages.add(message(1, 'Hola'));
      await open(tester, '');
      reads.calls.clear();

      chat.emit(MessageAdded(message(2, 'Vale', userId: testUser.id)));
      await tester.pumpAndSettle();
      expect(reads.calls, isEmpty);

      chat.emit(MessageAdded(message(3, 'Genial')));
      await tester.pumpAndSettle();
      expect(reads.calls, ['counts']);
    });

    testWidgets('shows the day of an older message', (tester) async {
      chat.messages.add(message(1, 'Hola', at: DateTime(2027, 1, 14, 20)));
      await open(tester, '');

      expect(find.text('Ayer'), findsOneWidget);
    });

    testWidgets('invites to write, or says that it failed', (tester) async {
      await open(tester, '');
      expect(find.text('Escribe el primer mensaje'), findsOneWidget);

      chat.failure = ChatFailure.network;
      await tester.pumpWidget(const SizedBox());
      await open(tester, '');
      expect(find.text('No hemos podido cargar los mensajes'), findsOneWidget);
    });
  });
}
