import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/app/router.dart';
import 'package:rumbo/core/clock_provider.dart';
import 'package:rumbo/features/auth/presentation/auth_state_provider.dart';
import 'package:rumbo/features/notifications/data/notifications_repository.dart';
import 'package:rumbo/features/notifications/data/push_messaging.dart';
import 'package:rumbo/features/notifications/domain/notifications_failure.dart';
import 'package:rumbo/features/notifications/domain/unseen_notification.dart';
import 'package:rumbo/features/notifications/presentation/notification_texts.dart';

/// On the devices without push, tells what happened while the app was closed
/// or in the background, when it starts and when it comes back (ADR-0006). It
/// draws nothing of its own.
class NewsListener extends ConsumerStatefulWidget {
  const NewsListener({required this.child, super.key});

  final Widget child;

  /// Older news is not worth telling.
  static const maxAge = Duration(days: 7);

  @override
  ConsumerState<NewsListener> createState() => _NewsListenerState();
}

class _NewsListenerState extends ConsumerState<NewsListener> {
  late final AppLifecycleListener _lifecycle;

  /// A check in progress: coming back twice quickly reads once.
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onShow: _check);
    // At startup and after every sign-in.
    ref.listenManual(
      currentUserProvider.select((user) => user?.id),
      fireImmediately: true,
      (_, userId) {
        if (userId != null) unawaited(_check());
      },
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    // Where push works, the notifications already arrived as such.
    if (_checking ||
        ref.read(pushMessagingProvider).isSupported ||
        ref.read(currentUserProvider) == null) {
      return;
    }
    _checking = true;
    try {
      final repository = ref.read(notificationsRepositoryProvider);
      final now = ref.read(clockProvider)();
      final since = now.subtract(NewsListener.maxAge);
      final unseen = await repository.fetchUnseen(since: since);
      if (!mounted || unseen.isEmpty) return;
      final onScreen = _eventOnScreen();
      final news = [
        for (final notification in unseen)
          // The screen of an event already shows what changed in it, but
          // not that it was repeated.
          if (!notification.isOutdatedAt(now) &&
              (notification.eventId != onScreen ||
                  notification.repeatId != null))
            notification,
      ];
      // All of them, also the ones left out: they need not be told again.
      unawaited(
        repository.markSeen(unseen.map((n) => n.id)).catchError(_ignore),
      );
      _show(news);
    } on NotificationsFailure {
      // Nothing to tell the user: the next time the app comes back, it tries
      // again.
    } finally {
      _checking = false;
    }
  }

  static void _ignore(Object _) {}

  String? _eventOnScreen() {
    final segments = ref
        .read(routerProvider)
        .routerDelegate
        .currentConfiguration
        .uri
        .pathSegments;
    return segments.length >= 2 && segments[0] == 'events' ? segments[1] : null;
  }

  void _show(List<UnseenNotification> news) {
    if (news.isEmpty) return;
    final only = news.length == 1 ? news.single : null;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          only == null
              ? newsCountMessage(news.length)
              : '${only.eventTitle}: ${notificationText(only)}',
        ),
        duration: const Duration(seconds: 8),
        persist: false,
        action: SnackBarAction(
          label: 'Ver',
          onPressed: () => only == null ? _showList(news) : _open(only),
        ),
      ),
    );
  }

  void _open(UnseenNotification notification) =>
      ref.read(routerProvider).go(notification.route);

  /// This widget is above the navigator of the router, so its own context
  /// cannot open a sheet: the one of the navigator can.
  void _showList(List<UnseenNotification> news) {
    final navigator = ref.read(routerProvider).routerDelegate.navigatorKey;
    final context = navigator.currentContext;
    if (context == null) return;
    unawaited(
      showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (context) => _NewsSheet(
          news: news,
          onOpen: (notification) {
            Navigator.pop(context);
            _open(notification);
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _NewsSheet extends StatelessWidget {
  const _NewsSheet({required this.news, required this.onOpen});

  final List<UnseenNotification> news;
  final void Function(UnseenNotification notification) onOpen;

  static IconData _icon(NotificationKind kind) => switch (kind) {
    NotificationKind.memberJoined => Icons.person_add_alt,
    NotificationKind.pollOpened ||
    NotificationKind.pollClosed => Icons.how_to_vote_outlined,
    NotificationKind.eventChanged => Icons.edit_calendar_outlined,
    NotificationKind.eventCancelled => Icons.event_busy,
    NotificationKind.eventReminder => Icons.alarm,
    // Not among the news, but the switch has to cover it.
    NotificationKind.chatMessage => Icons.chat_bubble_outline,
    NotificationKind.eventRepeated => Icons.event_repeat,
  };

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.only(bottom: 16),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Semantics(
              header: true,
              child: Text(
                'Novedades',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
          ),
          // Newest first, as in the notification center.
          for (final notification in news.reversed)
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 24),
              leading: Icon(_icon(notification.kind)),
              title: Text(notification.eventTitle),
              subtitle: Text(notificationText(notification)),
              onTap: () => onOpen(notification),
            ),
        ],
      ),
    );
  }
}
