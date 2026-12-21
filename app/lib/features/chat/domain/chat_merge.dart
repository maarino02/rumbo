import 'package:rumbo/features/chat/domain/message.dart';
import 'package:rumbo/features/chat/domain/messages_page.dart';

// How a change turns the messages on screen into the new ones. The three
// functions are pure and idempotent: a message may arrive twice, as the
// answer to sending it and as a notice. When nothing changes, they return the
// same object, so the screen is not built again.

/// [page] with [message] in its place, by id: it may arrive after a newer one.
MessagesPage withMessageAdded(MessagesPage page, Message message) {
  // Among the ones not loaded yet: adding it would leave a gap in between. It
  // comes with them.
  if (page.from case final from? when message.id < from) return page;
  // Newest first. Usually it is the newest one, and the search ends at once.
  final index = page.messages.indexWhere((m) => m.id <= message.id);
  if (index != -1 && page.messages[index].id == message.id) return page;
  return MessagesPage(
    messages: [...page.messages]
      ..insert(index == -1 ? page.messages.length : index, message),
    from: page.from,
  );
}

/// [page] without the message [messageId]. Most deletes are of other events,
/// and then the page stays the same.
MessagesPage withMessageRemoved(MessagesPage page, int messageId) {
  if (!page.messages.any((m) => m.id == messageId)) return page;
  return MessagesPage(
    messages: [
      for (final message in page.messages)
        if (message.id != messageId) message,
    ],
    from: page.from,
  );
}

/// [page] followed by [older], the messages just before `page.from`.
MessagesPage withOlder(MessagesPage page, MessagesPage older) => MessagesPage(
  messages: [
    ...page.messages,
    for (final message in older.messages)
      if (page.from case final from? when message.id < from) message,
  ],
  from: older.from,
);
