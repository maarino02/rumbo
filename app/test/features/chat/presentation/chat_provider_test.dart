import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/features/chat/data/chat_repository.dart';
import 'package:rumbo/features/chat/domain/chat_change.dart';
import 'package:rumbo/features/chat/domain/chat_failure.dart';
import 'package:rumbo/features/chat/domain/messages_page.dart';
import 'package:rumbo/features/chat/presentation/chat_provider.dart';
import 'package:rumbo/features/events/data/events_repository.dart';
import 'package:rumbo/features/events/presentation/event_providers.dart';

import '../../../helpers/fake_auth_repository.dart';
import '../../../helpers/fake_chat_repository.dart';
import '../../../helpers/fake_events_repository.dart';

void main() {
  // The notifiers listen to the app's lifecycle, which needs the binding.
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeChatRepository repository;
  late FakeEventsRepository events;
  late ProviderContainer container;

  setUp(() {
    repository = FakeChatRepository();
    events = FakeEventsRepository();
    container = ProviderContainer.test(
      retry: (_, _) => null,
      overrides: [
        chatRepositoryProvider.overrideWithValue(repository),
        eventsRepositoryProvider.overrideWithValue(events),
      ],
    );
  });

  final provider = chatProvider('event-1');
  ChatNotifier notifier() => container.read(provider.notifier);
  MessagesPage page() => container.read(provider).requireValue;
  List<int> ids() => [for (final message in page().messages) message.id];

  /// Everything that is ready to run, runs.
  Future<void> settle() => Future<void>.delayed(Duration.zero);

  /// Opens the chat with the messages 1 to [count] in the server.
  Future<void> open(int count) async {
    repository.messages.addAll([
      for (var id = 1; id <= count; id++) testMessage(id),
    ]);
    container.listen(provider, (_, _) {});
    await container.read(provider.future);
    repository.reads.clear();
  }

  /// The ids from [newest] down to [oldest].
  List<int> range(int newest, int oldest) => [
    for (var id = newest; id >= oldest; id--) id,
  ];

  group('real time', () {
    test('shows a new message without loading again, once', () async {
      await open(2);

      repository
        ..emit(MessageAdded(testMessage(3)))
        ..emit(MessageAdded(testMessage(3)));
      await settle();

      expect(ids(), [3, 2, 1]);
      expect(repository.reads, isEmpty);
    });

    test('removes a deleted message and ignores those of others', () async {
      await open(2);

      repository
        ..emit(const MessageRemoved(99))
        ..emit(const MessageRemoved(1));
      await settle();

      expect(ids(), [2]);
      expect(repository.reads, isEmpty);
    });

    test('a new connection loads everything on screen again', () async {
      await open(120);
      await notifier().loadOlder();
      repository.reads.clear();
      // While there was no connection.
      repository.messages
        ..removeWhere((m) => m.id == 60)
        ..add(testMessage(121));

      repository.emit(const ChatSubscribed());
      await settle();

      expect(repository.reads, ['from 21']);
      expect(ids(), range(121, 21)..remove(60));
      expect(page().hasOlder, isTrue);
    });

    test('a chat without older messages is loaded whole', () async {
      await open(2);

      repository.emit(const ChatChanged());
      await settle();

      expect(repository.reads, ['all']);
      expect(ids(), [2, 1]);
    });
  });

  group('loadOlder', () {
    test('adds the previous messages, page by page, up to the first', () async {
      await open(120);
      expect(ids(), range(120, 71));

      await notifier().loadOlder();
      expect(ids(), range(120, 21));
      expect(page().hasOlder, isTrue);

      await notifier().loadOlder();
      expect(ids(), range(120, 1));
      expect(page().hasOlder, isFalse);

      await notifier().loadOlder();
      expect(repository.reads, ['before 71', 'before 21']);
    });

    test('works when everything on screen was deleted', () async {
      await open(60);
      for (final id in range(60, 11)) {
        repository.emit(MessageRemoved(id));
      }
      await settle();
      expect(ids(), isEmpty);

      await notifier().loadOlder();

      expect(ids(), range(10, 1));
    });

    test('asked twice at once, loads once', () async {
      await open(60);

      await Future.wait([notifier().loadOlder(), notifier().loadOlder()]);

      expect(repository.reads, ['before 11']);
      expect(ids(), range(60, 1));
    });

    test('if it fails, keeps the messages and can be tried again', () async {
      await open(60);
      repository.failure = ChatFailure.network;

      await expectLater(notifier().loadOlder(), throwsA(ChatFailure.network));
      expect(ids(), range(60, 11));

      repository.failure = null;
      await notifier().loadOlder();
      expect(ids(), range(60, 1));
    });

    test('what happens meanwhile is applied to it', () async {
      await open(60);
      repository.messages.removeWhere((m) => m.id == 4);
      final pending = repository.olderPending = Completer();
      final loading = notifier().loadOlder();
      await settle();

      // Message 5 was read before it was deleted, and message 4 was saved
      // late, after the read.
      repository
        ..emit(const MessageRemoved(5))
        ..emit(MessageAdded(testMessage(4)))
        ..emit(MessageAdded(testMessage(61)));
      await settle();
      pending.complete();
      await loading;

      expect(ids(), range(61, 1)..remove(5));
    });

    test('a reload that ends later does not undo it', () async {
      await open(60);
      final reload = repository.reloadPending = Completer();
      repository.emit(const ChatSubscribed());
      await settle();

      final loading = notifier().loadOlder();
      await settle();
      reload.complete();
      await loading;

      expect(ids(), range(60, 1));
      expect(page().hasOlder, isFalse);
    });

    test('a connection lost meanwhile loads it all again', () async {
      await open(60);
      final pending = repository.olderPending = Completer();
      final loading = notifier().loadOlder();
      await settle();

      // Deleted without a notice.
      repository.messages.removeWhere((m) => m.id == 5);
      repository.emit(const ChatSubscribed());
      await settle();
      pending.complete();
      await loading;
      await settle();

      expect(repository.reads, ['before 11', 'from 11', 'all']);
      expect(ids(), range(60, 1)..remove(5));
    });

    test('leaves no gap if a reload left out the oldest messages', () async {
      await open(60);
      final pending = repository.olderPending = Completer();
      final loading = notifier().loadOlder();
      await settle();

      repository.maxReloaded = 20;
      repository.emit(const ChatSubscribed());
      await settle();
      pending.complete();
      await loading;

      expect(ids(), range(60, 41));
      await notifier().loadOlder();
      expect(ids(), range(60, 1));
    });

    test('does nothing if the chat was closed meanwhile', () async {
      await open(60);
      final pending = repository.olderPending = Completer();
      final loading = notifier().loadOlder();
      await settle();

      container.dispose();
      pending.complete();

      await expectLater(loading, completes);
      expect(repository.subscriptions, 0);
    });
  });

  group('send', () {
    test('shows the message as saved, only once', () async {
      await open(1);

      await notifier().send(' Llego tarde ');
      final sent = page().messages.first;
      repository.emit(MessageAdded(sent));
      await settle();

      expect(ids(), [2, 1]);
      expect(sent.body, 'Llego tarde');
      expect(sent.userId, testUser.id);
      expect(repository.reads, isEmpty);
    });

    test('if the answer is lost, shows whether it was saved', () async {
      await open(1);
      repository.failureAfterSending = ChatFailure.network;

      await expectLater(notifier().send('Hola'), throwsA(ChatFailure.network));
      await settle();

      expect(ids(), [2, 1]);
    });

    test('if the user is no longer a member, asks the event', () async {
      await open(1);
      container.listen(eventProvider('event-1'), (_, _) {});
      await settle();
      final before = events.eventFetches;
      repository.failure = ChatFailure.notMember;

      await expectLater(
        notifier().send('Hola'),
        throwsA(ChatFailure.notMember),
      );
      await settle();

      expect(events.eventFetches, greaterThan(before));
      expect(repository.reads, isEmpty);
    });

    test('too many messages change nothing', () async {
      await open(1);
      repository.failure = ChatFailure.tooMany;

      await expectLater(notifier().send('Hola'), throwsA(ChatFailure.tooMany));
      await settle();

      expect(ids(), [1]);
      expect(repository.reads, isEmpty);
    });

    test('does nothing else if the chat was closed meanwhile', () async {
      await open(1);
      final pending = repository.sendPending = Completer();
      final sending = notifier().send('Hola');

      container.dispose();
      pending.complete();

      await expectLater(sending, completes);
    });
  });

  group('delete', () {
    test('removes the message without waiting for the notice', () async {
      await open(2);

      await notifier().delete(2);

      expect(ids(), [1]);
      expect(repository.reads, isEmpty);
    });

    test('if it was already gone, loads the chat again', () async {
      await open(2);
      repository.messages.removeWhere((m) => m.id == 2);

      await expectLater(notifier().delete(2), throwsA(ChatFailure.notFound));
      await settle();

      expect(ids(), [1]);
    });
  });
}
