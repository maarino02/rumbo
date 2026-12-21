import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/features/chat/data/chat_repository.dart';
import 'package:rumbo/features/chat/domain/chat_change.dart';
import 'package:rumbo/features/chat/domain/chat_failure.dart';
import 'package:rumbo/features/chat/domain/message.dart';
import 'package:rumbo/features/chat/domain/message_text.dart';
import 'package:rumbo/features/chat/domain/messages_page.dart';

import 'fake_auth_repository.dart';

/// A message of `user-2`.
Message testMessage(int id, {String userId = 'user-2', String? body}) =>
    Message(
      id: id,
      userId: userId,
      body: body ?? 'Mensaje $id',
      createdAt: DateTime.utc(2099, 1, 15, 19).add(Duration(minutes: id)),
    );

/// An in-memory [ChatRepository] with the chat of one event. What it sends
/// is written by the signed-in user ([testUser]).
class FakeChatRepository extends Fake implements ChatRepository {
  /// The messages in the server, in any order.
  final messages = <Message>[];

  /// When set, the next calls throw it.
  ChatFailure? failure;

  /// When set, [send] saves the message and then throws it: the answer was
  /// lost.
  ChatFailure? failureAfterSending;

  /// When set, reading waits for it after having read, as an answer that is
  /// on its way: [olderPending] for older messages, [reloadPending] for
  /// [fetchFrom].
  Completer<void>? olderPending;
  Completer<void>? reloadPending;

  /// When set, sending waits for it.
  Completer<void>? sendPending;

  /// How many messages [fetchFrom] returns at most.
  int maxReloaded = ChatRepository.maxReloaded;

  /// What was asked, in order: `latest`, `before 40`, `from 40`, `all`.
  final reads = <String>[];

  final _subscriptions = <StreamController<ChatChange>>[];

  /// How many subscriptions are open.
  int get subscriptions => _subscriptions.length;

  @override
  Stream<ChatChange> watchMessages(String eventId) {
    late final StreamController<ChatChange> controller;
    controller = StreamController(
      onListen: () {
        _subscriptions.add(controller);
        controller.add(const ChatSubscribed());
      },
      onCancel: () => _subscriptions.remove(controller),
    );
    return controller.stream;
  }

  /// Sends [change] to every open subscription, as Realtime would. It does
  /// not change [messages]: change them first if the test needs it.
  void emit(ChatChange change) {
    for (final subscription in _subscriptions) {
      subscription.add(change);
    }
  }

  @override
  Future<MessagesPage> fetchPage(String eventId, {int? before}) async {
    reads.add(before == null ? 'latest' : 'before $before');
    final found = _newestFirst((id) => before == null || id < before);
    final page = found.take(ChatRepository.pageSize).toList();
    if (before != null) await olderPending?.future;
    if (failure case final failure?) throw failure;
    return MessagesPage(
      messages: page,
      from: found.length > page.length ? page.last.id : null,
    );
  }

  @override
  Future<MessagesPage> fetchFrom(String eventId, int? from) async {
    reads.add(from == null ? 'all' : 'from $from');
    final found = _newestFirst((id) => from == null || id >= from)
        .take(maxReloaded)
        .toList();
    await reloadPending?.future;
    if (failure case final failure?) throw failure;
    return MessagesPage(
      messages: found,
      from: found.length == maxReloaded ? found.last.id : from,
    );
  }

  List<Message> _newestFirst(bool Function(int id) test) =>
      messages.where((m) => test(m.id)).toList()
        ..sort((a, b) => b.id.compareTo(a.id));

  @override
  Future<Message> send(String eventId, String text) async {
    await sendPending?.future;
    if (failure case final failure?) throw failure;
    final last = messages.fold(0, (max, m) => m.id > max ? m.id : max);
    final message = testMessage(
      last + 1,
      userId: testUser.id,
      body: messageBody(text),
    );
    messages.add(message);
    if (failureAfterSending case final failure?) throw failure;
    return message;
  }

  @override
  Future<void> delete(int messageId) async {
    if (failure case final failure?) throw failure;
    final before = messages.length;
    messages.removeWhere((m) => m.id == messageId);
    if (messages.length == before) throw ChatFailure.notFound;
  }
}
