import 'package:flutter/foundation.dart';
import 'package:rumbo/features/chat/domain/message.dart';

/// Something that happened to the chat of an event, as the real-time
/// subscription reports it.
@immutable
sealed class ChatChange {
  const ChatChange();
}

/// The subscription is ready, for the first time or after the connection
/// came back. Changes may have been missed before it, so the messages must
/// be loaded again.
final class ChatSubscribed extends ChatChange {
  const ChatSubscribed();

  @override
  bool operator ==(Object other) => other is ChatSubscribed;

  @override
  int get hashCode => (ChatSubscribed).hashCode;

  @override
  String toString() => 'ChatSubscribed()';
}

/// Something changed and the notice could not be read, so the messages must
/// be loaded again.
final class ChatChanged extends ChatChange {
  const ChatChanged();

  @override
  bool operator ==(Object other) => other is ChatChanged;

  @override
  int get hashCode => (ChatChanged).hashCode;

  @override
  String toString() => 'ChatChanged()';
}

/// A member wrote a message. It may come after another one with a greater id:
/// the database gives the ids before the messages are saved.
final class MessageAdded extends ChatChange {
  const MessageAdded(this.message);

  final Message message;

  @override
  bool operator ==(Object other) =>
      other is MessageAdded && other.message == message;

  @override
  int get hashCode => message.hashCode;

  @override
  String toString() => 'MessageAdded($message)';
}

/// A message was deleted. Deletes cannot be filtered by event, so it may be
/// of another event: only its id is known.
final class MessageRemoved extends ChatChange {
  const MessageRemoved(this.messageId);

  final int messageId;

  @override
  bool operator ==(Object other) =>
      other is MessageRemoved && other.messageId == messageId;

  @override
  int get hashCode => messageId.hashCode;

  @override
  String toString() => 'MessageRemoved($messageId)';
}
