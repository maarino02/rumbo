import 'package:flutter/foundation.dart';

/// How the chat of an event stands for the signed-in user: how many messages
/// of others they have not read, and whether they muted it (ADR-0009).
@immutable
class ChatUnread {
  const ChatUnread({required this.unread, required this.muted});

  /// Builds it from a row of `chat_unread_counts()`, keyed by its event.
  /// Throws a [FormatException] if it cannot read it.
  static (String, ChatUnread) fromJson(Map<String, dynamic> json) =>
      switch (json) {
        {
          'event_id': final String eventId,
          'unread': final int unread,
          'muted': final bool muted,
        } =>
          (eventId, ChatUnread(unread: unread, muted: muted)),
        _ => throw const FormatException(
          'Unexpected row of chat_unread_counts',
        ),
      };

  /// A chat with nothing to read, as one that the server has not told about.
  static const none = ChatUnread(unread: 0, muted: false);

  /// The server stops counting here.
  static const maxCounted = 100;

  final int unread;
  final bool muted;

  /// The number to show: past 99, "99+".
  String get label => unread > 99 ? '99+' : '$unread';

  ChatUnread copyWith({int? unread, bool? muted}) =>
      ChatUnread(unread: unread ?? this.unread, muted: muted ?? this.muted);

  @override
  bool operator ==(Object other) =>
      other is ChatUnread && other.unread == unread && other.muted == muted;

  @override
  int get hashCode => Object.hash(unread, muted);

  @override
  String toString() => 'ChatUnread(unread: $unread, muted: $muted)';
}
