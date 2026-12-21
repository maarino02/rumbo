import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/features/chat/domain/messages_page.dart';
import 'package:rumbo/features/chat/presentation/chat_provider.dart';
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
      appBar: AppBar(title: const Text('Chat')),
      body: SafeArea(
        child: switch ((event, chat)) {
          // The errors are matched on AsyncValue and not on AsyncError: while
          // Riverpod tries again on its own, the state is an AsyncLoading that
          // carries the error.
          //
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

/// The messages and the field to write. Stateful for the scroll: someone
/// reading older messages must not lose their place when a new one arrives.
class _Chat extends StatefulWidget {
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
  State<_Chat> createState() => _ChatState();
}

class _ChatState extends State<_Chat> {
  final _scroll = ScrollController();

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
    // Right click deletes a message, so the menu of the browser must not open
    // on top. The text field shows the one of Flutter instead.
    if (kIsWeb) unawaited(BrowserContextMenu.disableContextMenu());
  }

  @override
  void dispose() {
    _scroll.dispose();
    if (kIsWeb) unawaited(BrowserContextMenu.enableContextMenu());
    super.dispose();
  }

  void _onScroll() {
    final away = _scroll.position.pixels > _bottom;
    if (away == (_heldAt != null)) return;
    final newest = widget.page.messages.firstOrNull?.id;
    setState(() => _heldAt = away ? newest : null);
  }

  void _toBottom() {
    setState(() => _heldAt = null);
    // The list is reversed: its start is the bottom.
    if (_scroll.hasClients) _scroll.jumpTo(0);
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
