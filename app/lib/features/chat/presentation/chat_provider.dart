import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rumbo/core/presentation/live_notifier.dart';
import 'package:rumbo/features/chat/data/chat_repository.dart';
import 'package:rumbo/features/chat/domain/chat_change.dart';
import 'package:rumbo/features/chat/domain/chat_failure.dart';
import 'package:rumbo/features/chat/domain/chat_merge.dart';
import 'package:rumbo/features/chat/domain/message.dart';
import 'package:rumbo/features/chat/domain/messages_page.dart';
import 'package:rumbo/features/events/presentation/event_providers.dart';

/// The chat of an event, kept up to date in real time: its latest messages,
/// the older ones asked for with [ChatNotifier.loadOlder], and the operations
/// that change them.
///
/// Someone who is no longer a member gets an empty chat, not an error: that
/// is how Row-Level Security answers. `eventProvider` tells them apart.
final chatProvider = AsyncNotifierProvider.autoDispose
    .family<ChatNotifier, MessagesPage, String>(ChatNotifier.new);

class ChatNotifier extends LiveNotifier<MessagesPage, ChatChange> {
  ChatNotifier(this.eventId);

  final String eventId;

  /// The load of older messages that is running, if any.
  Future<void>? _loadingOlder;

  /// What happened while the older messages were loading: they may have been
  /// read before it. `null` when they are not loading.
  List<ChatChange>? _meanwhile;

  @override
  Stream<ChatChange> watchChanges() =>
      ref.watch(chatRepositoryProvider).watchMessages(eventId);

  /// The latest messages the first time. After that, everything on screen
  /// again: messages may have been deleted, or have arrived late.
  @override
  Future<MessagesPage> fetch() {
    final repository = ref.read(chatRepositoryProvider);
    return switch (state.value) {
      null => repository.fetchPage(eventId),
      final page => repository.fetchFrom(eventId, page.from),
    };
  }

  @override
  bool isSubscribed(ChatChange change) => change is ChatSubscribed;

  @override
  MessagesPage? apply(MessagesPage data, ChatChange change) => switch (change) {
    MessageAdded(:final message) => withMessageAdded(data, message),
    MessageRemoved(:final messageId) => withMessageRemoved(data, messageId),
    ChatSubscribed() || ChatChanged() => null,
  };

  @override
  void onChange(ChatChange change) {
    _meanwhile?.add(change);
    super.onChange(change);
  }

  /// Loads the messages before the ones on screen, if there are any. Calling
  /// it again while it runs waits for the same load. Throws a [ChatFailure]
  /// if it cannot; the messages are then left as they were.
  Future<void> loadOlder() => _loadingOlder ??= _loadOlder().whenComplete(() {
    _loadingOlder = null;
    _meanwhile = null;
  });

  Future<void> _loadOlder() async {
    final from = state.value?.from;
    if (from == null) return;
    final meanwhile = _meanwhile = [];
    var older = await ref
        .read(chatRepositoryProvider)
        .fetchPage(eventId, before: from);
    // A reload that is running would replace the messages without these.
    while (ref.mounted && reloading != null) {
      await reloading;
    }
    if (!ref.mounted) return;
    final page = state.value;
    // The reload left out the oldest messages, so these no longer follow the
    // ones on screen. Asking again brings the right ones.
    if (page == null || page.from != from) return;

    var missed = false;
    for (final change in meanwhile) {
      final applied = apply(older, change);
      if (applied == null) {
        missed = true;
      } else {
        older = applied;
      }
    }
    state = AsyncData(withOlder(page, older));
    // The connection dropped meanwhile, and that reload did not include them.
    if (missed) unawaited(reload());
  }

  /// Sends a message and shows it as saved, without waiting for the real-time
  /// notice. Throws a [ChatFailure] if it cannot.
  Future<void> send(String text) async {
    final Message saved;
    try {
      saved = await ref.read(chatRepositoryProvider).send(eventId, text);
    } on ChatFailure catch (failure) {
      if (ref.mounted) _checkAfter(failure);
      rethrow;
    }
    // The screen may have been closed while sending.
    if (!ref.mounted) return;
    onChange(MessageAdded(saved));
  }

  /// Deletes a message of the user for everybody. Throws a [ChatFailure] if
  /// it cannot.
  Future<void> delete(int messageId) async {
    try {
      await ref.read(chatRepositoryProvider).delete(messageId);
    } on ChatFailure catch (failure) {
      if (ref.mounted) _checkAfter(failure);
      rethrow;
    }
    if (!ref.mounted) return;
    onChange(MessageRemoved(messageId));
  }

  /// Loads again what [failure] puts in doubt.
  void _checkAfter(ChatFailure failure) {
    switch (failure) {
      // It may have worked, with the answer lost on the way back: the user
      // has to see it before trying again.
      case ChatFailure.network:
      // Deleted from another device.
      case ChatFailure.notFound:
        unawaited(reload());
      // The event is no longer theirs to see: loading it again says so.
      case ChatFailure.notMember:
        unawaited(ref.read(eventProvider(eventId).notifier).reload());
      case ChatFailure.tooMany:
      case ChatFailure.invalidMessage:
      case ChatFailure.unknown:
    }
  }
}
