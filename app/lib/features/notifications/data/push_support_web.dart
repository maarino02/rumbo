import 'dart:js_interop';
import 'dart:js_interop_unsafe';

/// Whether the browser has what web push needs: in JavaScript,
/// `'PushManager' in window && 'Notification' in window`.
///
/// Safari on iPhone does not, unless the page was added to the home screen.
/// Firebase could also tell, but only after downloading its code.
bool get browserSupportsPush =>
    globalContext.has('PushManager') && globalContext.has('Notification');
