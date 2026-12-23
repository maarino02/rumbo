import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/app/router.dart';
import 'package:rumbo/app/routes.dart';
import 'package:rumbo/features/auth/presentation/auth_state_provider.dart';
import 'package:rumbo/features/chat/presentation/chat_unread_provider.dart';
import 'package:rumbo/features/notifications/data/notifications_repository.dart';
import 'package:rumbo/features/notifications/data/push_messaging.dart';
import 'package:rumbo/features/notifications/domain/notifications_status.dart';
import 'package:rumbo/features/notifications/domain/push_message.dart';
import 'package:rumbo/features/notifications/presentation/notifications_notifier.dart';

/// Shows the notifications that arrive while the app is in front, opens the
/// event (or its chat) of the ones the user taps, and marks as seen the ones of
/// the event on screen. It draws nothing of its own.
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

  late final GoRouterDelegate _routes;

  /// The event last marked as seen, while its screens are open: going from the
  /// event to its map and back marks nothing again.
  String? _seenEventId;

  @override
  void initState() {
    super.initState();
    // Also hears the first route: this widget is above the router, so it
    // starts listening before the router sets it.
    _routes = ref.read(routerProvider).routerDelegate..addListener(_markSeen);
    // listenManual: `ref.listen` is only for build.
    ref.listenManual(notificationsProvider, fireImmediately: true, (_, next) {
      final on = next.value == NotificationsStatus.on;
      if (on && _subscriptions.isEmpty) _start();
      if (!on) _stop();
    });
  }

  @override
  void dispose() {
    _routes.removeListener(_markSeen);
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
      messaging.opened().listen(_open, onError: ignore),
    ]);
  }

  void _stop() {
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    _subscriptions.clear();
  }

  /// What the user is looking at is no longer new, on any device (ADR-0006).
  void _markSeen() {
    if (!mounted) return;
    final eventId = _eventOnScreen();
    if (eventId == _seenEventId) return;
    _seenEventId = eventId;
    if (eventId == null || ref.read(currentUserProvider) == null) return;
    // Nobody waits for it: if it fails, the notifications show up once more.
    ref.read(notificationsRepositoryProvider).markEventSeen(eventId).ignore();
  }

  /// The id in `/events/<id>` and its sub-routes.
  String? _eventOnScreen() {
    final segments = ref
        .read(routerProvider)
        .routerDelegate
        .currentConfiguration
        .uri
        .pathSegments;
    return segments.length >= 2 &&
            segments[0] == 'events' &&
            '/events/${segments[1]}' != AppRoutes.newEvent
        ? segments[1]
        : null;
  }

  void _show(PushMessage message) {
    // The numbers of unread messages are not in real time.
    if (message.opensChat) {
      unawaited(ref.read(chatUnreadProvider.notifier).reload());
    }
    final path = ref
        .read(routerProvider)
        .routerDelegate
        .currentConfiguration
        .uri
        .path;
    // The screen of the event and its chat already change in real time.
    if (path == AppRoutes.event(message.eventId) || path == _routeOf(message)) {
      return;
    }
    final text = [?message.title, ?message.body].join(': ');
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(text),
        duration: const Duration(seconds: 6),
        // With an action, it would stay until it is tapped.
        persist: false,
        action: SnackBarAction(label: 'Ver', onPressed: () => _open(message)),
      ),
    );
  }

  /// If the user has left the event meanwhile, its screen says so.
  void _open(PushMessage message) =>
      ref.read(routerProvider).go(_routeOf(message));

  static String _routeOf(PushMessage message) => message.opensChat
      ? AppRoutes.chat(message.eventId)
      : AppRoutes.event(message.eventId);

  @override
  Widget build(BuildContext context) => widget.child;
}
