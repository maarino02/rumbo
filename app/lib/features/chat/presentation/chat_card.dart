import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/app/routes.dart';
import 'package:rumbo/core/now_provider.dart';
import 'package:rumbo/features/auth/presentation/auth_state_provider.dart';
import 'package:rumbo/features/chat/domain/message.dart';
import 'package:rumbo/features/chat/presentation/chat_provider.dart';
import 'package:rumbo/features/chat/presentation/chat_texts.dart';
import 'package:rumbo/features/events/domain/event_member.dart';
import 'package:rumbo/features/events/presentation/event_dates.dart';

/// The way into the chat, in the screen of an event: its last message.
class ChatCard extends ConsumerWidget {
  const ChatCard({required this.eventId, required this.members, super.key});

  final String eventId;

  /// `null` while they load.
  final List<EventMember>? members;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chat = ref.watch(chatProvider(eventId));
    final myId = ref.watch(currentUserProvider)?.id;
    final last = chat.value?.messages.firstOrNull;
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      // The ripple of the tap stays inside the rounded corners.
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        leading: const Icon(Icons.chat_bubble_outline),
        title: const Text('Chat'),
        subtitle: Text(
          switch (chat) {
            _ when last != null => _summary(last, mine: last.userId == myId),
            AsyncValue(hasValue: true) => 'Escribe el primer mensaje',
            // Also while Riverpod tries again on its own.
            AsyncValue(hasError: true) => 'No hemos podido cargar los mensajes',
            _ => 'Cargando…',
          },
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: last == null
            ? null
            : Text(_when(last.createdAt, ref.watch(nowProvider))),
        onTap: () => context.go(AppRoutes.chat(eventId)),
      ),
    );
  }

  /// In one line: a message may have several.
  String _summary(Message message, {required bool mine}) {
    final author = mine ? 'Tú' : authorName(message.userId, members);
    return '$author: ${message.body.replaceAll(RegExp(r'\s+'), ' ')}';
  }

  /// The time if it is of today, and otherwise the day.
  static String _when(DateTime createdAt, DateTime now) =>
      DateUtils.isSameDay(createdAt.toLocal(), now.toLocal())
      ? formatTime(createdAt)
      : formatChatDay(createdAt, now);
}
