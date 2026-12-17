import 'dart:js_interop';
import 'dart:js_interop_unsafe';

// What follows asks the browser directly. The Firebase plugin can do the same,
// but only after downloading its code from Google: nobody should contact it
// before saying yes, and browsers only show the question right after a tap.

/// `external`: the body is in JavaScript, with the name in the annotation.
@JS('Notification.permission')
external String get _permission;

@JS('Notification.requestPermission')
external JSPromise<JSString> _requestPermission();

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
