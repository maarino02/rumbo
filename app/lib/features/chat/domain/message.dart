import 'package:flutter/foundation.dart';

/// A message in the chat of an event: a row of `messages`.
///
/// It says who wrote it only by id, as the real-time notices do. The name and
/// the photo come from the members of the event, and whoever is not among
/// them has left.
@immutable
class Message {
  const Message({
    required this.id,
    required this.userId,
    required this.body,
    required this.createdAt,
  });

  /// Builds a message from a row. Throws a [FormatException] if it cannot
  /// read it.
  factory Message.fromJson(Map<String, dynamic> json) => switch (json) {
    {
      'id': final int id,
      'user_id': final String userId,
      'body': final String body,
      'created_at': final String createdAt,
    } =>
      Message(
        id: id,
        userId: userId,
        body: body,
        createdAt: DateTime.parse(createdAt),
      ),
    // Without the row: the text of a message must not end up in a log.
    _ => throw const FormatException('Unexpected row of messages'),
  };

  /// Grows with every message, so it also gives their order.
  final int id;

  /// The author.
  final String userId;
  final String body;
  final DateTime createdAt;

  @override
  bool operator ==(Object other) =>
      other is Message &&
      other.id == id &&
      other.userId == userId &&
      other.body == body &&
      other.createdAt == createdAt;

  @override
  int get hashCode => Object.hash(id, userId, body, createdAt);

  /// Leaves the text out: it is private, and this ends up in logs.
  @override
  String toString() => 'Message(id: $id, userId: $userId)';
}
