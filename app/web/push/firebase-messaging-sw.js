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
// A tap on a notification opens its event. Firebase has its own answer to the tap, but with
// a tab already open it only brings it to the front, whatever it shows; and on GitHub Pages
// it could be the tab of another project, because all of them share the domain. This
// listener is added before loading Firebase, so it runs first and stops the other one.
self.addEventListener('notificationclick', (event) => {
  // Where Firebase keeps the message it received.
  const eventId = event.notification.data?.FCM_MSG?.data?.event_id;
  if (!eventId) return;
  event.stopImmediatePropagation();
  event.notification.close();
  event.waitUntil(openEvent(eventId));
});

async function openEvent(eventId) {
  // The folder of the app, one above this file.
  const app = new URL('../', self.location.href).href;
  // Uncontrolled: the tabs of the app are outside the scope of this worker.
  const tabs = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
  const tab = tabs.find(({ url }) => url.startsWith(app));
  if (!tab) return self.clients.openWindow(`${app}events/${encodeURIComponent(eventId)}`);
  await tab.focus();
  // The app goes to the event without loading again: browser_push_web.dart listens to this.
  tab.postMessage({ openEventId: eventId });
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
