# Install Rumbo on an iPhone

Rumbo is not in the App Store, and the project has no paid Apple Developer account
([ADR-0004](adr/0004-ios-without-paid-developer-account.md)). To use it on an iPhone, you
build it on a Mac and sign it with your own free Apple Account.

**The app stops opening after 7 days.** That is a limit of the free account: to go on using
it, install it again.

## What you need

- A Mac with the current version of Xcode, opened at least once so that it finishes its
  installation.
- Flutter 3.50.1, the version pinned in `app/pubspec.yaml`. Follow
  [Set up iOS development](https://docs.flutter.dev/platform-integration/ios/setup) until
  `flutter doctor` shows no problem in the Xcode section.
- An iPhone with iOS 15 or later and its cable. The Live Activity needs iOS 16.2.
- An Apple Account. The free one is enough.

## 1. Get the code

```sh
git clone https://github.com/maarino02/rumbo.git
cd rumbo/app
flutter pub get
flutter build ios --config-only --release --dart-define-from-file=config/production.json
open ios/Runner.xcworkspace
```

`config/production.json` points the app to the hosted backend. It only holds public values.

## 2. Sign it with your account

1. In Xcode, open **Settings > Apple Accounts** and sign in.
2. Connect the iPhone, unlock it and accept the messages about trusting the computer.
3. In the list on the left, select the **Runner** project, and then the **Signing &
   Capabilities** tab.
4. Do this for **two** targets, **Runner** and **TripActivity** (the Live Activity, which is
   a program of its own):
   - Turn on **Automatically manage signing**.
   - In **Team**, choose your name followed by "(Personal Team)".

If Xcode says that the bundle identifier is not available, another account has already
registered it. Change it in both targets, and keep the second one starting with the first:

| Target       | Bundle identifier                                 |
|--------------|---------------------------------------------------|
| Runner       | `io.github.maarino02.rumbo.yourname`              |
| TripActivity | `io.github.maarino02.rumbo.yourname.TripActivity` |

These changes are only for you: do not commit them.

## 3. Prepare the iPhone

On iOS 16 or later, turn on
[Developer Mode](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device):
**Settings > Privacy & Security > Developer Mode**. The iPhone restarts and asks again. If
the option is not there, connect the iPhone to the Mac with Xcode open and look again.

## 4. Install it

```sh
flutter run --release --dart-define-from-file=config/production.json
```

Use `--release`: a debug build only opens from the Mac.

The first time, the iPhone refuses to open the app because it does not know who signed it.
Go to **Settings > General > VPN & Device Management**, choose your account, trust it and
open the app. From then on it works without the Mac.

## When the 7 days are over

Connect the iPhone and repeat step 4. Install it over the old one, without deleting it, to
keep your session. A free account also has a limit of three apps per device and ten
identifiers every seven days; Rumbo uses two of them, so do not change them each time.

## What to check

iOS is built on every pull request, but the project is developed without an iPhone: the
Live Activity has not been tried on a device yet. With two accounts in the same event, with a
place on the map and starting in less than an hour:

- [ ] "Compartir mi ubicación" asks for permission, and "while using the app" is enough.
- [ ] The Live Activity appears on the lock screen with the title, the arrival time, the
      distance and how you travel. On an iPhone with Dynamic Island, the time is there too.
- [ ] Walk for some minutes **with the iPhone locked**: the hour of the last update changes,
      and the other person sees you move. This is the most uncertain part: iOS may delay the
      updates.
- [ ] Stand still for more than two minutes: the text is dimmed.
- [ ] Tapping the Live Activity opens the map of the event.
- [ ] "Parar" takes it away at once, and so does "He llegado".
- [ ] Share again and close the app from the app switcher. The Live Activity stays, and goes
      away when you open the app.
- [ ] After someone joins your event or opens a poll, going back to the app shows it.

If something fails, note the model, the version of iOS and what was on the screen.
