import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/features/chat/domain/chat_failure.dart';
import 'package:rumbo/features/chat/domain/chat_unread.dart';
import 'package:rumbo/features/chat/domain/messages_page.dart';
import 'package:rumbo/features/chat/presentation/chat_provider.dart';
import 'package:rumbo/features/chat/presentation/chat_texts.dart';
import 'package:rumbo/features/chat/presentation/chat_unread_provider.dart';
import 'package:rumbo/features/chat/presentation/message_field.dart';
import 'package:rumbo/features/chat/presentation/message_list.dart';
import 'package:rumbo/features/events/domain/event_failure.dart';
import 'package:rumbo/features/events/domain/event_member.dart';
import 'package:rumbo/features/events/presentation/event_not_found.dart';
import 'package:rumbo/features/events/presentation/event_providers.dart';

/// The chat of an event.
class ChatScreen extends ConsumerWidget {
  const ChatScreen({required this.eventId, super.key});

  final String eventId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final event = ref.watch(eventProvider(eventId));
    final chat = ref.watch(chatProvider(eventId));
    final members = ref.watch(eventMembersProvider(eventId)).value;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Chat'),
        // Only once it is known that the user is a member.
        actions: [if (event.hasValue) _MuteButton(eventId: eventId)],
      ),
      body: SafeArea(
        child: switch ((event, chat)) {
          // Only the event tells: for someone who is no longer a member, the
          // chat is empty and gives no error.
          (AsyncValue(error: EventFailure.notFound), _) =>
            const EventNotFound(),
          // Until the event is known, an empty chat could be that too.
          (AsyncValue(hasValue: false, hasError: false), _) => const Center(
            child: CircularProgressIndicator(),
          ),
          (_, AsyncValue(value: final page?)) => _Chat(
            eventId: eventId,
            page: page,
            members: members,
          ),
          (_, AsyncValue(hasError: true)) => _LoadError(
            onRetry: () => ref.invalidate(chatProvider(eventId)),
          ),
          _ => const Center(child: CircularProgressIndicator()),
        },
      ),
    );
  }
}

/// Mutes or unmutes the notifications of the chat. The icon shows how they
/// are, and the tooltip what tapping does.
class _MuteButton extends ConsumerWidget {
  const _MuteButton({required this.eventId});

  final String eventId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final muted = ref.watch(
      chatUnreadProvider.select(
        (counts) => (counts.value?[eventId] ?? ChatUnread.none).muted,
      ),
    );
    return IconButton(
      tooltip: muted ? 'Activar avisos del chat' : 'Silenciar chat',
      icon: Icon(
        muted ? Icons.notifications_off_outlined : Icons.notifications_outlined,
      ),
      onPressed: () => _toggle(context, ref, mute: !muted),
    );
  }

  Future<void> _toggle(
    BuildContext context,
    WidgetRef ref, {
    required bool mute,
  }) async {
    // Read before the wait: the screen may be gone after it.
    final messenger = ScaffoldMessenger.of(context);
    String text;
    try {
      await ref
          .read(chatUnreadProvider.notifier)
          .setMuted(eventId, muted: mute);
      text = mute
          ? 'Chat silenciado. Seguirás recibiendo los demás avisos.'
          : 'Avisos del chat activados.';
    } on ChatFailure catch (failure) {
      text = chatFailureMessage(failure);
    }
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }
}

/// The messages and the field to write. Stateful for the scroll: someone
/// reading older messages must not lose their place when a new one arrives.
///
/// What is on screen is marked as read, but only while the app is visible:
/// in the background, messages may still arrive that nobody is reading.
class _Chat extends ConsumerStatefulWidget {
  const _Chat({
    required this.eventId,
    required this.page,
    required this.members,
  });

  final String eventId;
  final MessagesPage page;

  /// `null` while they load.
  final List<EventMember>? members;

  @override
  ConsumerState<_Chat> createState() => _ChatState();
}

class _ChatState extends ConsumerState<_Chat> {
  final _scroll = ScrollController();
  late final AppLifecycleListener _lifecycle;

  /// While the user reads older messages, the id of the newest one in the
  /// list: the ones that arrive later wait behind a button. `null` at the
  /// bottom, where they are shown at once.
  int? _heldAt;

  /// How far from the bottom still counts as being there.
  static const _bottom = 48.0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _lifecycle = AppLifecycleListener(onShow: _markRead);
    _markReadAfterBuild();
    // Right click deletes a message, so the menu of the browser must not open
    // on top. The text field shows the one of Flutter instead.
    if (kIsWeb) unawaited(BrowserContextMenu.disableContextMenu());
  }

  @override
  void didUpdateWidget(_Chat oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A new message, or the older ones loaded.
    if (widget.page != oldWidget.page) _markReadAfterBuild();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _scroll.dispose();
    if (kIsWeb) unawaited(BrowserContextMenu.enableContextMenu());
    super.dispose();
  }

  void _onScroll() {
    final away = _scroll.position.pixels > _bottom;
    if (away == (_heldAt != null)) return;
    final newest = widget.page.messages.firstOrNull?.id;
    setState(() => _heldAt = away ? newest : null);
    if (!away) _markRead();
  }

  void _toBottom() {
    setState(() => _heldAt = null);
    // The list is reversed: its start is the bottom.
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _markRead();
  }

  /// A provider cannot change while the widgets build: initState and
  /// didUpdateWidget run during the build, so they wait for its end.
  void _markReadAfterBuild() =>
      WidgetsBinding.instance.addPostFrameCallback((_) => _markRead());

  /// Marks as read up to the newest message on screen: the ones held behind
  /// the button are not.
  void _markRead() {
    if (!mounted) return;
    final visible = switch (WidgetsBinding.instance.lifecycleState) {
      AppLifecycleState.hidden ||
      AppLifecycleState.paused ||
      AppLifecycleState.detached => false,
      // Inactive is still on screen, for example under a dialog of the
      // system. `null` before the platform has said anything.
      _ => true,
    };
    final newest = _heldAt ?? widget.page.messages.firstOrNull?.id;
    if (!visible || newest == null) return;
    ref.read(chatUnreadProvider.notifier).markRead(widget.eventId, newest);
  }

  @override
  Widget build(BuildContext context) {
    final page = widget.page;
    final shown = switch (_heldAt) {
      null => page,
      final heldAt => MessagesPage(
        messages: [
          for (final message in page.messages)
            if (message.id <= heldAt) message,
        ],
        from: page.from,
      ),
    };
    final waiting = page.messages.length - shown.messages.length;
    return Column(
      children: [
        Expanded(
          // Stack draws its children on top of each other, like
          // `position: absolute` in CSS.
          child: Stack(
            alignment: Alignment.bottomCenter,
            children: [
              MessageList(
                eventId: widget.eventId,
                page: shown,
                members: widget.members,
                controller: _scroll,
              ),
              if (waiting > 0)
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: FilledButton.icon(
                    onPressed: _toBottom,
                    icon: const Icon(Icons.arrow_downward),
                    label: Text(
                      waiting == 1
                          ? '1 mensaje nuevo'
                          : '$waiting mensajes nuevos',
                    ),
                  ),
                ),
            ],
          ),
        ),
        MessageField(eventId: widget.eventId, onSent: _toBottom),
      ],
    );
  }
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('No hemos podido cargar el chat.'),
          const SizedBox(height: 16),
          FilledButton(onPressed: onRetry, child: const Text('Reintentar')),
        ],
      ),
    );
  }
}
