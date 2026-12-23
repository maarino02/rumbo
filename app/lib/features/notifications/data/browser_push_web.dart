import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:rumbo/features/notifications/domain/push_message.dart';

// What follows asks the browser directly. The Firebase plugin can do the same,
// but only after downloading its code from Google: nobody should contact it
// before saying yes, and browsers only show the question right after a tap.

/// `external`: the body is in JavaScript, with the name in the annotation.
@JS('Notification.permission')
external String get _permission;

@JS('Notification.requestPermission')
external JSPromise<JSString> _requestPermission();

@JS('navigator.serviceWorker.addEventListener')
external void _addWorkerListener(String type, JSFunction listener);

@JS('navigator.serviceWorker.removeEventListener')
external void _removeWorkerListener(String type, JSFunction listener);

/// Gives a type to a JavaScript object, at no cost: it does not wrap it.
extension type _MessageEvent(JSObject _) implements JSObject {
  external JSAny? get data;
}

/// Whether the browser has what web push needs: in JavaScript,
/// `'PushManager' in window && 'Notification' in window`.
///
/// Safari on iPhone does not, unless the page was added to the home screen.
bool get browserSupportsPush =>
    globalContext.has('PushManager') && globalContext.has('Notification');

/// Whether the user lets this page show notifications.
bool get browserAllowsNotifications => _permission == 'granted';

/// Asks the user, unless they already answered, and returns whether the page
/// can show notifications.
Future<bool> askBrowserForNotifications() async =>
    (await _requestPermission().toDart).toDart == 'granted';

@JS('navigator.serviceWorker.getRegistration')
external JSPromise<_WorkerRegistration?> _getWorkerRegistration(String path);

extension type _WorkerRegistration(JSObject _) implements JSObject {
  external _PushManager get pushManager;
}

extension type _PushManager(JSObject _) implements JSObject {
  external JSPromise<JSObject?> getSubscription();
}

/// Whether the browser keeps the subscription of the service worker at
/// [workerPath]. It deletes it when the user takes the permission away.
Future<bool> browserHasPushSubscription(String workerPath) async {
  final registration = await _getWorkerRegistration(workerPath).toDart;
  return await registration?.pushManager.getSubscription().toDart != null;
}

/// The notifications that the user tapped while the app was open in a tab:
/// `web/push/firebase-messaging-sw.js` brings the tab to the front and sends
/// it the event, the kind and the new event of a repetition. Without a tab it
/// opens one at the address that [PushMessage.route] would give, and there is
/// nothing to hear here.
Stream<PushMessage> get browserOpened {
  late final StreamController<PushMessage> controller;
  // One function kept in a variable: each `toJS` creates a different one, and
  // the browser only removes the one that was added.
  final listener = (_MessageEvent message) {
    // Firebase sends its own messages the same way: those have no such field.
    if (message.data case final JSObject data
        when data.isA<JSObject>() && data.has('openEventId')) {
      String? text(String key) => switch (data[key]) {
        final JSAny value when value.isA<JSString>() =>
          (value as JSString).toDart,
        _ => null,
      };
      if (text('openEventId') case final id?) {
        controller.add(
          PushMessage(
            eventId: id,
            kind: text('openKind'),
            repeatId: text('openRepeatId'),
          ),
        );
      }
    }
  }.toJS;
  controller = StreamController(
    onListen: () => _addWorkerListener('message', listener),
    onCancel: () => _removeWorkerListener('message', listener),
  );
  return controller.stream;
}
