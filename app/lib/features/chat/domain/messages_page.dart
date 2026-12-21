import 'package:flutter/foundation.dart';
import 'package:rumbo/features/chat/domain/message.dart';

/// The messages of a chat from one of them on, newest first.
@immutable
class MessagesPage {
  const MessagesPage({required this.messages, required this.from});

  final List<Message> messages;

  /// Every message with this id or a greater one is in [messages], and there
  /// are older ones that are not. `null` if the whole chat is here.
  ///
  /// The message with this id may be gone: deleting it changes nothing about
  /// what was loaded.
  final int? from;

  bool get hasOlder => from != null;

  @override
  bool operator ==(Object other) =>
      other is MessagesPage &&
      listEquals(other.messages, messages) &&
      other.from == from;

  @override
  int get hashCode => Object.hash(Object.hashAll(messages), from);

  @override
  String toString() => 'MessagesPage($messages, from: $from)';
}
