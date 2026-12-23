import 'package:material_ui/material_ui.dart';
import 'package:rumbo/features/chat/domain/chat_unread.dart';

/// How many messages of a chat are unread, on the icon of the chat. Grey when
/// the chat is muted. Draws nothing when there are none.
class ChatUnreadBadge extends StatelessWidget {
  const ChatUnreadBadge({required this.chat, super.key});

  final ChatUnread chat;

  @override
  Widget build(BuildContext context) {
    if (chat.unread == 0) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    // One label for screen readers instead of the icon and the number apart.
    return Semantics(
      label: unreadMessagesLabel(chat),
      excludeSemantics: true,
      child: Badge(
        label: Text(chat.label),
        backgroundColor: chat.muted ? scheme.outline : null,
        child: const Icon(Icons.chat_bubble_outline),
      ),
    );
  }
}

/// What a screen reader says about the unread messages of a chat.
String unreadMessagesLabel(ChatUnread chat) {
  final count = chat.unread == 1
      ? '1 mensaje sin leer'
      : '${chat.label} mensajes sin leer';
  return chat.muted ? '$count, chat silenciado' : count;
}
