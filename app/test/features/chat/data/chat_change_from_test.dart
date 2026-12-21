import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/features/chat/data/chat_repository.dart';
import 'package:rumbo/features/chat/domain/chat_change.dart';
import 'package:rumbo/features/chat/domain/message.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _row = <String, dynamic>{
  'id': 7,
  'event_id': 'eeeeeeee-0000-0000-0000-000000000001',
  'user_id': 'user-2',
  'body': 'Llego tarde',
  'created_at': '2027-01-15T19:00:00+00:00',
};

void main() {
  /// A notice as the SDK builds it from what the server sends.
  PostgresChangePayload notice(
    PostgresChangeEvent event, {
    Map<String, dynamic> newRecord = const {},
    Map<String, dynamic> oldRecord = const {},
  }) => PostgresChangePayload(
    schema: 'public',
    table: 'messages',
    commitTimestamp: DateTime.utc(2027),
    eventType: event,
    newRecord: newRecord,
    oldRecord: oldRecord,
    errors: null,
  );

  test('a new row carries the message', () {
    expect(
      ChatRepository.chatChangeFrom(
        notice(PostgresChangeEvent.insert, newRecord: _row),
      ),
      MessageAdded(Message.fromJson(_row)),
    );
  });

  test('a deleted row carries only its id', () {
    expect(
      ChatRepository.chatChangeFrom(
        notice(PostgresChangeEvent.delete, oldRecord: {'id': 7}),
      ),
      const MessageRemoved(7),
    );
  });

  test('a notice it cannot read means loading again', () {
    for (final payload in [
      notice(PostgresChangeEvent.insert),
      notice(PostgresChangeEvent.insert, newRecord: {..._row, 'body': null}),
      notice(PostgresChangeEvent.delete),
    ]) {
      expect(ChatRepository.chatChangeFrom(payload), const ChatChanged());
    }
  });
}
