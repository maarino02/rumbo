import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/core/now_provider.dart';
import 'package:rumbo/core/presentation/widgets/confirm_dialog.dart';
import 'package:rumbo/features/auth/presentation/auth_state_provider.dart';
import 'package:rumbo/features/chat/domain/chat_failure.dart';
import 'package:rumbo/features/chat/domain/message.dart';
import 'package:rumbo/features/chat/domain/messages_page.dart';
import 'package:rumbo/features/chat/presentation/chat_provider.dart';
import 'package:rumbo/features/chat/presentation/chat_texts.dart';
import 'package:rumbo/features/events/domain/event_member.dart';
import 'package:rumbo/features/events/presentation/event_dates.dart';
import 'package:rumbo/features/profile/presentation/widgets/profile_avatar.dart';

/// The messages of a chat, the newest one at the bottom. The older ones load
/// on their own when scrolling up to them.
class MessageList extends ConsumerWidget {
  const MessageList({
    required this.eventId,
    required this.page,
    required this.members,
    required this.controller,
    super.key,
  });

  final String eventId;
  final MessagesPage page;

  /// `null` while they load.
  final List<EventMember>? members;
  final ScrollController controller;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final messages = page.messages;
    if (messages.isEmpty && !page.hasOlder) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: Text(
            'Aún no hay mensajes. Escribe el primero.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    final now = ref.watch(nowProvider);
    final myId = ref.watch(currentUserProvider)?.id;
    // The builder only builds what is on screen or close to it, so a long
    // chat costs the same as a short one.
    return ListView.builder(
      controller: controller,
      // Index 0, the newest message, at the bottom.
      reverse: true,
      padding: const EdgeInsets.all(8),
      itemCount: messages.length + (page.hasOlder ? 1 : 0),
      itemBuilder: (context, index) {
        if (index == messages.length) {
          // Built only when it comes close to the screen. After a page it is
          // at another index, so the next one has its own loader.
          return _OlderLoader(eventId: eventId);
        }
        final message = messages[index];
        // The one above on screen. Unknown if it is not loaded yet.
        final above = messages.elementAtOrNull(index + 1);
        final newDay = above == null
            ? !page.hasOlder
            : !DateUtils.isSameDay(
                message.createdAt.toLocal(),
                above.createdAt.toLocal(),
              );
        final row = _MessageRow(
          eventId: eventId,
          message: message,
          member: members?.where((m) => m.userId == message.userId).firstOrNull,
          author: authorName(message.userId, members),
          mine: message.userId == myId,
          startsGroup: newDay || above?.userId != message.userId,
        );
        if (!newDay) return row;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [_Day(formatChatDay(message.createdAt, now)), row],
        );
      },
    );
  }
}

class _Day extends StatelessWidget {
  const _Day(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Semantics(
        header: true,
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.labelMedium,
        ),
      ),
    );
  }
}

/// A message: the user's on the right, the others on the left with the photo
/// and the name of the author in the first one of each group.
class _MessageRow extends ConsumerWidget {
  const _MessageRow({
    required this.eventId,
    required this.message,
    required this.member,
    required this.author,
    required this.mine,
    required this.startsGroup,
  });

  final String eventId;
  final Message message;

  /// The author, or `null` if they have left or the members are loading.
  final EventMember? member;
  final String author;
  final bool mine;
  final bool startsGroup;

  static const _avatarRadius = 16.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final time = formatTime(message.createdAt);
    // Each background color of the theme comes with the one to write on it.
    final (background, foreground) = mine
        ? (colors.primaryContainer, colors.onPrimaryContainer)
        : (colors.surfaceContainerHighest, colors.onSurface);
    final onDelete = mine ? () => _delete(context, ref) : null;
    final bubble = Material(
      color: background,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onLongPress: onDelete,
        onSecondaryTap: onDelete,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (startsGroup && !mine)
                Text(
                  author,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: colors.primary,
                  ),
                ),
              Text(message.body, style: TextStyle(color: foreground)),
              Text(
                time,
                style: theme.textTheme.labelSmall?.copyWith(color: foreground),
              ),
            ],
          ),
        ),
      ),
    );
    return Padding(
      padding: EdgeInsets.only(top: startsGroup ? 8 : 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: mine
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        children: [
          if (!mine) ...[
            if (startsGroup)
              ExcludeSemantics(
                child: ProfileAvatar(
                  profile: member?.profile,
                  radius: _avatarRadius,
                ),
              )
            else
              const SizedBox(width: _avatarRadius * 2),
            const SizedBox(width: 8),
          ],
          // Flexible: as wide as the text needs, up to what is left.
          Flexible(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: min(480, MediaQuery.sizeOf(context).width * 0.75),
              ),
              // One sentence for screen readers, always with the author: the
              // screen only shows it in the first one of the group.
              child: Semantics(
                container: true,
                excludeSemantics: true,
                label: '${mine ? 'Tú' : author}, $time: ${message.body}',
                onLongPress: onDelete,
                onLongPressHint: mine ? 'Borrar' : null,
                child: bubble,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    // Taken before the dialog: this row may be gone when it closes.
    final messenger = ScaffoldMessenger.of(context);
    final confirmed = await confirmAction(
      context,
      title: '¿Borrar el mensaje?',
      message: 'Desaparecerá para todos los miembros.',
      confirmLabel: 'Borrar',
    );
    if (!confirmed || !context.mounted) return;
    try {
      await ref.read(chatProvider(eventId).notifier).delete(message.id);
    } on ChatFailure catch (failure) {
      messenger.showSnackBar(
        SnackBar(content: Text(chatFailureMessage(failure))),
      );
    }
  }
}

/// The top of the list while there are older messages: building it loads
/// them. If that fails, it offers to try again.
class _OlderLoader extends ConsumerStatefulWidget {
  const _OlderLoader({required this.eventId});

  final String eventId;

  @override
  ConsumerState<_OlderLoader> createState() => _OlderLoaderState();
}

class _OlderLoaderState extends ConsumerState<_OlderLoader> {
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      await ref.read(chatProvider(widget.eventId).notifier).loadOlder();
    } on ChatFailure {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Center(
        child: _failed
            ? TextButton(
                onPressed: () {
                  setState(() => _failed = false);
                  unawaited(_load());
                },
                child: const Text('No se han cargado más mensajes. Reintentar'),
              )
            : const CircularProgressIndicator(),
      ),
    );
  }
}
