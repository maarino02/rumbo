import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rumbo/features/auth/presentation/auth_state_provider.dart';
import 'package:rumbo/features/chat/data/chat_reads_repository.dart';
import 'package:rumbo/features/chat/domain/chat_failure.dart';
import 'package:rumbo/features/chat/domain/chat_unread.dart';

/// How the chat of each event of the signed-in user stands, by event: what
/// they have not read and whether they muted it (ADR-0009).
///
/// Not in real time, like the list of events: it loads again when the app
/// comes back to the foreground, and when the screens ask for it.
final chatUnreadProvider =
    AsyncNotifierProvider<ChatUnreadNotifier, Map<String, ChatUnread>>(
      ChatUnreadNotifier.new,
    );

class ChatUnreadNotifier extends AsyncNotifier<Map<String, ChatUnread>> {
  /// Grows with every change made here, and with every build: a load that
  /// started before one would undo it, so it loads again.
  int _changes = 0;

  /// The requests that change the server and have not been answered yet. A
  /// load waits for them, or it could bring what they are changing.
  final _pending = <Future<void>>{};

  /// The newest message marked as read in each event, so that showing the
  /// same chat again does not send the same request.
  final _markedUpTo = <String, int>{};

  /// The reload that is running, if any, and whether another one was asked
  /// for meanwhile.
  Future<void>? _reloading;
  bool _again = false;

  /// Runs again when another user signs in, or nobody is left.
  @override
  Future<Map<String, ChatUnread>> build() async {
    final userId = ref.watch(currentUserProvider.select((user) => user?.id));
    _changes++;
    _markedUpTo.clear();
    if (userId == null) return const {};
    final lifecycle = AppLifecycleListener(onShow: () => unawaited(reload()));
    ref.onDispose(lifecycle.dispose);
    return _fetch();
  }

  /// Loads again without showing it as loading. If it fails, the numbers on
  /// screen stay, and the next reload tries again.
  Future<void> reload() {
    if (_reloading case final reloading?) {
      _again = true;
      return reloading;
    }
    return _reloading = _reload().whenComplete(() => _reloading = null);
  }

  Future<void> _reload() async {
    do {
      _again = false;
      try {
        final counts = await _fetch();
        if (ref.mounted) state = AsyncData(counts);
      } on ChatFailure {
        // Keeps what is on screen.
      }
    } while (_again && ref.mounted);
  }

  /// The numbers of the server, once nothing changed them while they loaded.
  Future<Map<String, ChatUnread>> _fetch() async {
    while (true) {
      // A copy: the set changes while it waits.
      await Future.wait([..._pending]);
      if (ref.read(currentUserProvider) == null) return const {};
      final before = _changes;
      final counts = await ref.read(chatReadsRepositoryProvider).unreadCounts();
      if (before == _changes && _pending.isEmpty) return counts;
    }
  }

  /// Marks the chat of an event as read up to the message [upTo]: its number
  /// goes to 0 at once. If the request fails, the next time the chat is on
  /// screen tries again.
  void markRead(String eventId, int upTo) {
    if (upTo <= (_markedUpTo[eventId] ?? 0)) return;
    _markedUpTo[eventId] = upTo;
    _update(eventId, (chat) => chat.copyWith(unread: 0));
    unawaited(_markRead(eventId, upTo));
  }

  Future<void> _markRead(String eventId, int upTo) async {
    try {
      await _track(
        ref.read(chatReadsRepositoryProvider).markRead(eventId, upTo),
      );
    } on ChatFailure {
      if (_markedUpTo[eventId] == upTo) _markedUpTo.remove(eventId);
    }
  }

  /// Mutes or unmutes the chat of an event, at once. Throws a [ChatFailure]
  /// if it cannot; it is then left as it was.
  Future<void> setMuted(String eventId, {required bool muted}) async {
    final before = (state.value?[eventId] ?? ChatUnread.none).muted;
    _update(eventId, (chat) => chat.copyWith(muted: muted));
    try {
      await _track(
        ref.read(chatReadsRepositoryProvider).setMuted(eventId, muted: muted),
      );
    } on ChatFailure {
      if (ref.mounted) _update(eventId, (chat) => chat.copyWith(muted: before));
      rethrow;
    }
  }

  /// Changes what is on screen for one event. Without data there is nothing
  /// to change: the load that is running will bring it.
  void _update(String eventId, ChatUnread Function(ChatUnread chat) change) {
    _changes++;
    final data = state.value;
    if (data == null) return;
    state = AsyncData({
      ...data,
      eventId: change(data[eventId] ?? ChatUnread.none),
    });
  }

  /// Keeps [request] in [_pending] until it is answered, well or not.
  Future<void> _track(Future<void> request) {
    final settled = request.then<void>((_) {}, onError: (Object _) {});
    _pending.add(settled);
    unawaited(settled.whenComplete(() => _pending.remove(settled)));
    return request;
  }
}
