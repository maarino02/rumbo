import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/features/chat/domain/chat_unread.dart';

void main() {
  test('reads a row of chat_unread_counts', () {
    expect(
      ChatUnread.fromJson({'event_id': 'event-1', 'unread': 3, 'muted': true}),
      ('event-1', const ChatUnread(unread: 3, muted: true)),
    );
  });

  test('a row it cannot read is a FormatException', () {
    expect(
      () => ChatUnread.fromJson({'event_id': 'event-1', 'unread': '3'}),
      throwsFormatException,
    );
  });

  test('shows 99+ past 99', () {
    expect(const ChatUnread(unread: 99, muted: false).label, '99');
    expect(const ChatUnread(unread: 100, muted: false).label, '99+');
  });
}
