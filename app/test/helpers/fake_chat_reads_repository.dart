import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/features/chat/data/chat_reads_repository.dart';
import 'package:rumbo/features/chat/domain/chat_failure.dart';
import 'package:rumbo/features/chat/domain/chat_unread.dart';

/// An in-memory [ChatReadsRepository]: how each chat stands, as the server
/// would count it.
class FakeChatReadsRepository extends Fake implements ChatReadsRepository {
  /// What [unreadCounts] answers, by event.
  final counts = <String, ChatUnread>{};

  /// When set, the next calls throw it.
  ChatFailure? failure;

  /// When set, [unreadCounts] waits for it after having read, as an answer
  /// that is on its way.
  Completer<void>? countsPending;

  /// When set, [markRead] and [setMuted] wait for it before saving.
  Completer<void>? writePending;

  /// What was asked, in order: `counts`, `read event-1 42`,
  /// `mute event-1 true`.
  final calls = <String>[];

  @override
  Future<Map<String, ChatUnread>> unreadCounts() async {
    calls.add('counts');
    final answer = Map.of(counts);
    await countsPending?.future;
    if (failure case final failure?) throw failure;
    return answer;
  }

  @override
  Future<void> markRead(String eventId, int upTo) async {
    calls.add('read $eventId $upTo');
    await writePending?.future;
    if (failure case final failure?) throw failure;
    counts[eventId] = (counts[eventId] ?? ChatUnread.none).copyWith(unread: 0);
  }

  @override
  Future<void> setMuted(String eventId, {required bool muted}) async {
    calls.add('mute $eventId $muted');
    await writePending?.future;
    if (failure case final failure?) throw failure;
    counts[eventId] = (counts[eventId] ?? ChatUnread.none).copyWith(
      muted: muted,
    );
  }
}
