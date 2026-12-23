// Service worker of the web notifications: the browser runs it to show a notification
// even when no tab of the app is open.
//
// It lives in its own folder on purpose. A browser keeps one service worker per folder
// (its scope), and Flutter still ships one for the folder of the app that removes itself:
// sharing the folder, it would take this one, and the notifications, with it.
//
// A service worker cannot read the configuration of the app, so it is repeated here. A
// test checks that it matches lib/core/config/firebase_config.dart and that the version of
// the SDK is the one the Flutter plugin loads.
// A tap on a notification opens its event, the chat of the event for new messages, or the
// invitation to the new event for a repetition: the same as PushMessage.route in the app.
// Firebase has its own answer to the tap, but with a tab already open it only brings it to
// the front, whatever it shows; and on GitHub Pages it could be the tab of another project,
// because all of them share the domain. This listener is added before loading Firebase, so
// it runs first and stops the other one.
self.addEventListener('notificationclick', (event) => {
  // Where Firebase keeps the message it received.
  const data = event.notification.data?.FCM_MSG?.data;
  const eventId = data?.event_id;
  if (!eventId) return;
  event.stopImmediatePropagation();
  event.notification.close();
  event.waitUntil(openEvent(eventId, data.kind ?? null, data.repeat_id ?? null));
});

async function openEvent(eventId, kind, repeatId) {
  // The folder of the app, one above this file.
  const app = new URL('../', self.location.href).href;
  // Uncontrolled: the tabs of the app are outside the scope of this worker.
  const tabs = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
  const tab = tabs.find(({ url }) => url.startsWith(app));
  if (!tab) {
    const event = `${app}events/${encodeURIComponent(eventId)}`;
    if (kind === 'chat_message') return self.clients.openWindow(`${event}/chat`);
    if (kind === 'event_repeated' && repeatId) {
      return self.clients.openWindow(`${app}join/${encodeURIComponent(repeatId)}`);
    }
    return self.clients.openWindow(event);
  }
  await tab.focus();
  // The app decides where to go, as with a tap on a phone.
  tab.postMessage({ openEventId: eventId, openKind: kind, openRepeatId: repeatId });
}

importScripts('https://www.gstatic.com/firebasejs/13.4.0/firebase-app-compat.js');
importScripts('https://www.gstatic.com/firebasejs/13.4.0/firebase-messaging-compat.js');

firebase.initializeApp({
  apiKey: 'AIzaSyDUPiQRtUG3hytfCV0YDFy-Oy0aMZu8e8U',
  projectId: 'rumbo-quedadas',
  messagingSenderId: '339138674645',
  appId: '1:339138674645:web:dd2239c9e1c9195c0fc75c',
});

// Shows every notification that arrives while the app is not in front.
firebase.messaging();
