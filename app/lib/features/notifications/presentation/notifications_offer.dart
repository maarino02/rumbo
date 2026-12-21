import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/features/notifications/domain/notifications_failure.dart';
import 'package:rumbo/features/notifications/domain/notifications_status.dart';
import 'package:rumbo/features/notifications/presentation/notification_texts.dart';
import 'package:rumbo/features/notifications/presentation/notifications_notifier.dart';

/// Explains the notifications and offers to turn them on, only the first time
/// on this device. Called once the user is in an event: before, there is
/// nothing to be notified of.
///
/// Ends when the user answers. What comes next, the question of the system
/// included, goes on over the next screen.
Future<void> offerNotifications(BuildContext context, WidgetRef ref) async {
  if (ref.read(notificationsProvider).value != NotificationsStatus.notAsked) {
    return;
  }
  // Taken before: `ref` and `context` belong to a screen that may be gone.
  final notifier = ref.read(notificationsProvider.notifier);
  final messenger = ScaffoldMessenger.of(context);
  final accepted = await showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => const _OfferSheet(),
  );
  if (accepted ?? false) {
    unawaited(_enable(notifier, messenger));
  } else {
    // Also when it was closed without answering (null).
    await notifier.decline();
  }
}

Future<void> _enable(
  NotificationsNotifier notifier,
  ScaffoldMessengerState messenger,
) async {
  String? problem;
  try {
    if (await notifier.enable() == NotificationsStatus.blocked) {
      problem = 'Sin avisos. Puedes activarlos cuando quieras en tu perfil.';
    }
  } on NotificationsFailure catch (failure) {
    problem = notificationsFailureMessage(failure, enabling: true);
  }
  if (problem != null && messenger.mounted) {
    messenger.showSnackBar(SnackBar(content: Text(problem)));
  }
}

class _OfferSheet extends StatelessWidget {
  const _OfferSheet();

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(
                '¿Te avisamos?',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            const SizedBox(height: 8),
            const Text('Rumbo puede enviarte un aviso cuando:'),
            const ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.edit_calendar_outlined),
              title: Text('Cambie o se cancele una quedada'),
            ),
            const ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.alarm),
              title: Text('Falte poco para que empiece'),
            ),
            const ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.how_to_vote_outlined),
              title: Text('Se abra o se cierre una votación'),
            ),
            const ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.person_add_alt),
              title: Text('Alguien se una a una quedada que organizas'),
            ),
            const Text(
              'Los avisos nunca dicen dónde está nadie. Puedes cambiarlo '
              'cuando quieras en tu perfil.',
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Activar avisos'),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Ahora no'),
            ),
          ],
        ),
      ),
    );
  }
}
