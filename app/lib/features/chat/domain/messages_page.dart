import 'package:flutter/foundation.dart';
import 'package:rumbo/features/chat/domain/message.dart';

/// Some consecutive messages of a chat, newest first.
@immutable
class MessagesPage {
  const MessagesPage({required this.messages, required this.hasOlder});

  final List<Message> messages;

  /// Whether there are messages before the last one of [messages].
  final bool hasOlder;

  @override
  bool operator ==(Object other) =>
      other is MessagesPage &&
      listEquals(other.messages, messages) &&
      other.hasOlder == hasOlder;

  @override
  int get hashCode => Object.hash(Object.hashAll(messages), hasOlder);

  @override
  String toString() => 'MessagesPage($messages, hasOlder: $hasOlder)';
}
