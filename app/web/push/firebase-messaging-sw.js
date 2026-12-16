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
