import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/core/presentation/widgets/form_error_message.dart';
import 'package:rumbo/features/chat/domain/chat_failure.dart';
import 'package:rumbo/features/chat/domain/message_text.dart';
import 'package:rumbo/features/chat/presentation/chat_provider.dart';
import 'package:rumbo/features/chat/presentation/chat_texts.dart';

/// The field to write a message and the button to send it.
class MessageField extends ConsumerStatefulWidget {
  const MessageField({required this.eventId, required this.onSent, super.key});

  final String eventId;

  /// Called once a message is saved and in the chat.
  final VoidCallback onSent;

  @override
  ConsumerState<MessageField> createState() => _MessageFieldState();
}

class _MessageFieldState extends ConsumerState<MessageField> {
  final _text = TextEditingController();
  bool _sending = false;

  /// Why the last attempt failed, until the next one.
  ChatFailure? _failure;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final sent = _text.text;
    if (_sending || messageBody(sent) == null) return;
    setState(() {
      _sending = true;
      _failure = null;
    });
    try {
      await ref.read(chatProvider(widget.eventId).notifier).send(sent);
      if (!mounted) return;
      // What was written while sending is the next message: it stays.
      final now = _text.text;
      if (now.startsWith(sent)) _text.text = now.substring(sent.length);
      widget.onSent();
    } on ChatFailure catch (failure) {
      // The text stays, to try again.
      if (mounted) setState(() => _failure = failure);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  /// With a physical keyboard Enter sends and Shift + Enter breaks the line.
  /// The keyboard of a phone has no Shift + Enter, so there Enter breaks the
  /// line. In a browser, this is the system it runs on.
  static bool get _enterSends => switch (defaultTargetPlatform) {
    TargetPlatform.android || TargetPlatform.iOS => false,
    _ => true,
  };

  @override
  Widget build(BuildContext context) {
    final field = TextField(
      controller: _text,
      minLines: 1,
      maxLines: 5,
      keyboardType: TextInputType.multiline,
      textCapitalization: TextCapitalization.sentences,
      decoration: const InputDecoration(
        hintText: 'Mensaje',
        border: OutlineInputBorder(),
        isDense: true,
      ),
    );
    return Padding(
      padding: const EdgeInsets.all(8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_failure case final failure?)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: FormErrorMessage(chatFailureMessage(failure)),
            ),
          // Clicking the button counts as a click inside the field, so it
          // does not lose the focus: the next message can follow.
          TextFieldTapRegion(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: _enterSends
                      ? CallbackShortcuts(
                          bindings: {
                            const SingleActivator(LogicalKeyboardKey.enter):
                                _send,
                            const SingleActivator(
                              LogicalKeyboardKey.numpadEnter,
                            ): _send,
                          },
                          child: field,
                        )
                      : field,
                ),
                const SizedBox(width: 8),
                // Only this part is built again on every key.
                ValueListenableBuilder(
                  valueListenable: _text,
                  builder: (context, value, _) => _SendButton(
                    length: messageLength(value.text),
                    sending: _sending,
                    onPressed: messageBody(value.text) == null || _sending
                        ? null
                        : _send,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The button to send and, close to the limit, how many characters are used.
class _SendButton extends StatelessWidget {
  const _SendButton({
    required this.length,
    required this.sending,
    required this.onPressed,
  });

  final int length;
  final bool sending;
  final VoidCallback? onPressed;

  static const _showCountFrom = maxMessageLength - 100;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (length >= _showCountFrom)
          Text(
            '$length/$maxMessageLength',
            style: theme.textTheme.labelSmall?.copyWith(
              color: length > maxMessageLength ? theme.colorScheme.error : null,
            ),
          ),
        IconButton.filled(
          onPressed: onPressed,
          tooltip: 'Enviar',
          icon: sending
              ? const SizedBox.square(
                  dimension: 24,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.send),
        ),
      ],
    );
  }
}
