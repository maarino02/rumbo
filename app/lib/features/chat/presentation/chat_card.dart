import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/app/routes.dart';
import 'package:rumbo/core/now_provider.dart';
import 'package:rumbo/features/auth/presentation/auth_state_provider.dart';
import 'package:rumbo/features/chat/domain/chat_unread.dart';
import 'package:rumbo/features/chat/domain/message.dart';
import 'package:rumbo/features/chat/presentation/chat_provider.dart';
import 'package:rumbo/features/chat/presentation/chat_texts.dart';
import 'package:rumbo/features/chat/presentation/chat_unread_badge.dart';
import 'package:rumbo/features/chat/presentation/chat_unread_provider.dart';
import 'package:rumbo/features/events/domain/event_member.dart';
import 'package:rumbo/features/events/presentation/event_dates.dart';

/// The way into the chat, in the screen of an event: its last message, and
/// how many are unread.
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
    final unread = ref.watch(
      chatUnreadProvider.select(
        (counts) => counts.value?[eventId] ?? ChatUnread.none,
      ),
    );
    // The chat is in real time and the numbers are not: a new message from
    // someone else changes them. The first load is not a new message.
    ref.listen(
      chatProvider(eventId).select(
        (chat) =>
            chat.value?.messages.where((m) => m.userId != myId).firstOrNull?.id,
      ),
      (previous, next) {
        if (previous != null && next != previous) {
          unawaited(ref.read(chatUnreadProvider.notifier).reload());
        }
      },
    );
    final theme = Theme.of(context);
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
            AsyncValue(hasError: true) => 'No hemos podido cargar los mensajes',
            _ => 'Cargando…',
          },
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: unread.unread == 0
              ? null
              : const TextStyle(fontWeight: FontWeight.bold),
        ),
        trailing: last == null
            ? null
            : Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                spacing: 4,
                children: [
                  Text(_when(last.createdAt, ref.watch(nowProvider))),
                  if (unread.unread > 0)
                    Semantics(
                      label: unreadMessagesLabel(unread),
                      excludeSemantics: true,
                      child: Badge(
                        label: Text(unread.label),
                        backgroundColor: unread.muted
                            ? theme.colorScheme.outline
                            : null,
                      ),
                    ),
                ],
              ),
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
