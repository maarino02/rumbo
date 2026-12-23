import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/features/auth/data/auth_repository.dart';
import 'package:rumbo/features/chat/data/chat_reads_repository.dart';
import 'package:rumbo/features/chat/domain/chat_failure.dart';
import 'package:rumbo/features/chat/domain/chat_unread.dart';
import 'package:rumbo/features/chat/presentation/chat_unread_provider.dart';

import '../../../helpers/fake_auth_repository.dart';
import '../../../helpers/fake_chat_reads_repository.dart';

const _three = ChatUnread(unread: 3, muted: false);

void main() {
  // The notifier listens to the app's lifecycle, which needs the binding.
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  late FakeAuthRepository auth;
  late FakeChatReadsRepository reads;
  late ProviderContainer container;

  setUp(() {
    auth = FakeAuthRepository(user: testUser);
    reads = FakeChatReadsRepository()..counts['event-1'] = _three;
    container = ProviderContainer.test(
      retry: (_, _) => null,
      overrides: [
        authRepositoryProvider.overrideWithValue(auth),
        chatReadsRepositoryProvider.overrideWithValue(reads),
      ],
    );
  });
  tearDown(() => auth.close());

  ChatUnreadNotifier notifier() => container.read(chatUnreadProvider.notifier);
  ChatUnread? chat() => container.read(chatUnreadProvider).value?['event-1'];

  Future<void> load() async {
    container.listen(chatUnreadProvider, (_, _) {});
    await container.read(chatUnreadProvider.future);
    reads.calls.clear();
  }

  test('loads how each chat stands', () async {
    await load();
    expect(chat(), _three);
  });

  test('without a user, asks nothing', () async {
    await auth.close();
    auth = FakeAuthRepository();
    container = ProviderContainer.test(
      overrides: [
        authRepositoryProvider.overrideWithValue(auth),
        chatReadsRepositoryProvider.overrideWithValue(reads),
      ],
    );
    expect(await container.read(chatUnreadProvider.future), isEmpty);
    expect(reads.calls, isEmpty);
  });

  test('loads again when the app comes back to the foreground', () async {
    await load();
    reads.counts['event-1'] = const ChatUnread(unread: 5, muted: false);
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      binding.handleAppLifecycleStateChanged(state);
    }
    await pumpEventQueue();
    expect(reads.calls, ['counts']);
    expect(chat()?.unread, 5);
  });

  test('marking as read shows 0 at once, and asks once per message', () async {
    await load();
    reads.writePending = Completer();
    notifier().markRead('event-1', 42);
    expect(chat()?.unread, 0);

    notifier().markRead('event-1', 42);
    notifier().markRead('event-1', 40);
    reads.writePending!.complete();
    await pumpEventQueue();
    expect(reads.calls, ['read event-1 42']);
  });

  test('a load that started before marking as read does not undo it', () async {
    await load();
    reads.countsPending = Completer();
    final reloading = notifier().reload();
    await pumpEventQueue();
    notifier().markRead('event-1', 42);
    reads.countsPending!.complete();
    reads.countsPending = null;
    await reloading;

    // The first answer still had 3 unread: it was read again after the mark.
    expect(reads.calls, ['counts', 'read event-1 42', 'counts']);
    expect(chat()?.unread, 0);
  });

  test('a failed mark is tried again the next time', () async {
    await load();
    reads.failure = ChatFailure.network;
    notifier().markRead('event-1', 42);
    await pumpEventQueue();
    reads.failure = null;
    notifier().markRead('event-1', 42);
    await pumpEventQueue();
    expect(reads.calls, ['read event-1 42', 'read event-1 42']);
  });

  test('a failed reload keeps the numbers on screen', () async {
    await load();
    reads.failure = ChatFailure.network;
    await notifier().reload();
    expect(chat(), _three);
  });

  test('muting shows at once, and goes back if it fails', () async {
    await load();
    await notifier().setMuted('event-1', muted: true);
    expect(chat()?.muted, isTrue);
    expect(reads.calls, ['mute event-1 true']);

    reads.failure = ChatFailure.network;
    await expectLater(
      notifier().setMuted('event-1', muted: false),
      throwsA(ChatFailure.network),
    );
    expect(chat()?.muted, isTrue);
  });

  test('an event the server did not mention has nothing to read', () async {
    await load();
    await notifier().setMuted('event-2', muted: true);
    expect(
      container.read(chatUnreadProvider).value?['event-2'],
      const ChatUnread(unread: 0, muted: true),
    );
  });
}
