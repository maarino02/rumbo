import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rumbo/core/data/realtime_changes.dart';
import 'package:rumbo/core/data/supabase_client_provider.dart';
import 'package:rumbo/features/chat/domain/chat_change.dart';
import 'package:rumbo/features/chat/domain/chat_failure.dart';
import 'package:rumbo/features/chat/domain/message.dart';
import 'package:rumbo/features/chat/domain/message_text.dart';
import 'package:rumbo/features/chat/domain/messages_page.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final chatRepositoryProvider = Provider<ChatRepository>(
  (ref) => ChatRepository(ref.watch(supabaseClientProvider)),
);

/// Reads, sends and deletes the messages of an event.
///
/// Row-Level Security decides who can: the members of the event, and each
/// one only deletes their own messages.
class ChatRepository {
  ChatRepository(this._client);

  final SupabaseClient _client;

  /// How many messages [fetchPage] returns at most.
  static const pageSize = 50;

  /// How many messages [fetchFrom] returns at most. The API has the same
  /// limit and would cut the answer without saying so.
  static const maxReloaded = 1000;

  static const _columns = 'id, user_id, body, created_at';

  /// The latest messages of an event or, with [before], the ones just before
  /// the message with that id.
  Future<MessagesPage> fetchPage(String eventId, {int? before}) =>
      _guard(() async {
        var query = _client
            .from('messages')
            .select(_columns)
            .eq('event_id', eventId);
        if (before != null) query = query.lt('id', before);
        // One more than the page, only to know whether there are older ones.
        final rows = await query
            .order('id', ascending: false)
            .limit(pageSize + 1);
        final messages = rows.take(pageSize).map(Message.fromJson).toList();
        return MessagesPage(
          messages: messages,
          from: rows.length > pageSize ? messages.last.id : null,
        );
      });

  /// The messages of an event from the id [from] on, or the whole chat if it
  /// is `null`: what a [MessagesPage] has, as it is now. If there are more
  /// than [maxReloaded], the oldest ones are left out.
  Future<MessagesPage> fetchFrom(String eventId, int? from) => _guard(() async {
    var query = _client
        .from('messages')
        .select(_columns)
        .eq('event_id', eventId);
    if (from != null) query = query.gte('id', from);
    final rows = await query.order('id', ascending: false).limit(maxReloaded);
    final messages = rows.map(Message.fromJson).toList();
    return MessagesPage(
      messages: messages,
      // A full answer may have been cut.
      from: rows.length == maxReloaded ? messages.last.id : from,
    );
  });

  /// The changes to the chat of an event, as they happen, starting with
  /// [ChatSubscribed]. See [realtimeChanges].
  Stream<ChatChange> watchMessages(String eventId) => realtimeChanges(
    _client,
    channelName: 'chat:$eventId',
    tables: [
      TableChanges.inserts('messages', column: 'event_id', value: eventId),
      const TableChanges.deletes('messages'),
    ],
    subscribed: const ChatSubscribed(),
    changeFrom: chatChangeFrom,
  );

  /// Sends a message to the chat of an event and returns it as saved.
  Future<Message> send(String eventId, String text) => _guard(() async {
    final body = messageBody(text);
    if (body == null) throw ChatFailure.invalidMessage;
    final row = await _client
        .from('messages')
        // user_id comes from its default: the caller.
        .insert({'event_id': eventId, 'body': body})
        .select(_columns)
        .single();
    return Message.fromJson(row);
  });

  /// Deletes a message of the user, for everybody.
  Future<void> delete(int messageId) => _guard(() async {
    final rows = await _client
        .from('messages')
        .delete()
        .eq('id', messageId)
        .select('id');
    // Row-Level Security hides what the user cannot delete: nothing is
    // deleted and nothing fails.
    if (rows.isEmpty) throw ChatFailure.notFound;
  });

  /// Runs [action] and turns its errors into a [ChatFailure].
  Future<T> _guard<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on ChatFailure {
      // Already translated (for example, a delete that deleted nothing).
      rethrow;
    } on PostgrestException catch (error, stackTrace) {
      Error.throwWithStackTrace(_toFailure(error), stackTrace);
    } on FormatException catch (_, stackTrace) {
      // A row the app cannot read: not a network problem, although
      // FormatException is also an Exception.
      Error.throwWithStackTrace(ChatFailure.unknown, stackTrace);
    } on Exception catch (_, stackTrace) {
      // Anything else comes from the HTTP request itself.
      Error.throwWithStackTrace(ChatFailure.network, stackTrace);
    }
  }

  /// What a Realtime notice on `messages` means for the app.
  ///
  /// A notice it cannot read becomes [ChatChanged]: loading the messages
  /// again is always correct, only slower.
  @visibleForTesting
  static ChatChange chatChangeFrom(PostgresChangePayload payload) {
    if (payload.eventType == PostgresChangeEvent.delete) {
      return switch (payload.oldRecord) {
        {'id': final int id} => MessageRemoved(id),
        _ => const ChatChanged(),
      };
    }
    try {
      return MessageAdded(Message.fromJson(payload.newRecord));
    } on FormatException {
      return const ChatChanged();
    }
  }

  static ChatFailure _toFailure(PostgrestException error) =>
      switch (error.code) {
        // Raised by the trigger limit_message_rate().
        'PT429' => ChatFailure.tooMany,
        // insufficient_privilege: a policy rejected the message.
        '42501' => ChatFailure.notMember,
        // check_violation.
        '23514' => ChatFailure.invalidMessage,
        _ => ChatFailure.unknown,
      };
}
