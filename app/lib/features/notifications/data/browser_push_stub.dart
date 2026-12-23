import 'package:rumbo/features/notifications/domain/push_message.dart';

/// Outside the web there is no browser to ask. See `browser_push_web.dart`.
bool get browserSupportsPush => false;

bool get browserAllowsNotifications => false;

Future<bool> askBrowserForNotifications() async => false;

Stream<PushMessage> get browserOpened => const Stream.empty();

Future<bool> browserHasPushSubscription(String workerPath) async => false;
