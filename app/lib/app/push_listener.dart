import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/app/router.dart';
import 'package:rumbo/app/routes.dart';
import 'package:rumbo/features/notifications/data/push_messaging.dart';
import 'package:rumbo/features/notifications/domain/notifications_status.dart';
import 'package:rumbo/features/notifications/domain/push_message.dart';
import 'package:rumbo/features/notifications/presentation/notifications_notifier.dart';

/// Shows the notifications that arrive while the app is in front, and opens
/// the event of the ones the user taps. It draws nothing of its own.
///
/// Its listening is also what keeps this device registered from the start of
/// the app: a provider only runs while something listens to it.
class PushListener extends ConsumerStatefulWidget {
  const PushListener({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<PushListener> createState() => _PushListenerState();
}

class _PushListenerState extends ConsumerState<PushListener> {
  /// Empty while the notifications are off: listening starts Firebase.
  final _subscriptions = <StreamSubscription<void>>[];

  @override
  void initState() {
    super.initState();
    // listenManual: `ref.listen` is only for build.
    ref.listenManual(notificationsProvider, fireImmediately: true, (_, next) {
      final on = next.value == NotificationsStatus.on;
      if (on && _subscriptions.isEmpty) _start();
      if (!on) _stop();
    });
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }

  void _start() {
    final messaging = ref.read(pushMessagingProvider);
    // An error means that Firebase could not start: the app works without it,
    // and the next start tries again.
    void ignore(Object _) {}
    _subscriptions.addAll([
      messaging.received().listen(_show, onError: ignore),
      messaging.openedEvents().listen(_open, onError: ignore),
    ]);
  }

  void _stop() {
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    _subscriptions.clear();
  }

  void _show(PushMessage message) {
    final path = ref
        .read(routerProvider)
        .routerDelegate
        .currentConfiguration
        .uri
        .path;
    // The screen of the event already changes in real time.
    if (path == AppRoutes.event(message.eventId)) return;
    final text = [?message.title, ?message.body].join(': ');
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(text),
        duration: const Duration(seconds: 6),
        // With an action, it would stay until it is tapped.
        persist: false,
        action: SnackBarAction(
          label: 'Ver',
          onPressed: () => _open(message.eventId),
        ),
      ),
    );
  }

  /// If the user has left the event meanwhile, its screen says so.
  void _open(String eventId) =>
      ref.read(routerProvider).go(AppRoutes.event(eventId));

  @override
  Widget build(BuildContext context) => widget.child;
}
