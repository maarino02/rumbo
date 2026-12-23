import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rumbo/core/data/supabase_client_provider.dart';
import 'package:rumbo/features/chat/domain/chat_failure.dart';
import 'package:rumbo/features/chat/domain/chat_unread.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final chatReadsRepositoryProvider = Provider<ChatReadsRepository>(
  (ref) => ChatReadsRepository(ref.watch(supabaseClientProvider)),
);

/// What the signed-in user has read of each chat, and which ones they muted.
///
/// Only through the functions of the database: they never move what has been
/// read backwards, and they mark the notification of the chat as seen.
class ChatReadsRepository {
  ChatReadsRepository(this._client);

  final SupabaseClient _client;

  /// How each chat of the user's events stands, by event. An event that is
  /// not in it has nothing to read.
  Future<Map<String, ChatUnread>> unreadCounts() => _guard(() async {
    final rows = await _client.rpc<List<dynamic>>('chat_unread_counts');
    return Map.fromEntries(
      rows.cast<Map<String, dynamic>>().map((row) {
        final (eventId, unread) = ChatUnread.fromJson(row);
        return MapEntry(eventId, unread);
      }),
    );
  });

  /// Marks the chat of an event as read up to the message [upTo].
  Future<void> markRead(String eventId, int upTo) => _guard(
    () => _client.rpc<void>(
      'mark_chat_read',
      params: {'eid': eventId, 'up_to': upTo},
    ),
  );

  /// Mutes or unmutes the notifications of the chat of an event.
  Future<void> setMuted(String eventId, {required bool muted}) => _guard(
    () => _client.rpc<void>(
      'set_chat_muted',
      params: {'eid': eventId, 'mute': muted},
    ),
  );

  /// Runs [action] and turns its errors into a [ChatFailure].
  Future<T> _guard<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on PostgrestException catch (error, stackTrace) {
      Error.throwWithStackTrace(
        // insufficient_privilege: the policy of chat_reads only takes
        // members.
        error.code == '42501' ? ChatFailure.notMember : ChatFailure.unknown,
        stackTrace,
      );
    } on FormatException catch (_, stackTrace) {
      Error.throwWithStackTrace(ChatFailure.unknown, stackTrace);
    } on Exception catch (_, stackTrace) {
      Error.throwWithStackTrace(ChatFailure.network, stackTrace);
    }
  }
}
