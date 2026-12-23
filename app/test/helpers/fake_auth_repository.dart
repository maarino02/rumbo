import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:rumbo/app/app.dart';
import 'package:rumbo/app/retry.dart';
import 'package:rumbo/app/router.dart';
import 'package:rumbo/core/config/web_url_provider.dart';
import 'package:rumbo/core/presentation/map/osm_map_layers.dart';
import 'package:rumbo/features/auth/data/auth_repository.dart';
import 'package:rumbo/features/auth/domain/auth_failure.dart';
import 'package:rumbo/features/auth/domain/auth_user.dart';
import 'package:rumbo/features/auth/domain/sign_up_result.dart';
import 'package:rumbo/features/chat/data/chat_reads_repository.dart';
import 'package:rumbo/features/chat/data/chat_repository.dart';
import 'package:rumbo/features/events/data/events_repository.dart';
import 'package:rumbo/features/locations/data/device_location.dart';
import 'package:rumbo/features/locations/data/locations_repository.dart';
import 'package:rumbo/features/locations/data/trip_status.dart';
import 'package:rumbo/features/notifications/data/notification_settings_store.dart';
import 'package:rumbo/features/notifications/data/notifications_repository.dart';
import 'package:rumbo/features/notifications/data/push_devices_repository.dart';
import 'package:rumbo/features/notifications/data/push_messaging.dart';
import 'package:rumbo/features/places/data/place_search_repository.dart';
import 'package:rumbo/features/polls/data/polls_repository.dart';
import 'package:rumbo/features/profile/data/profile_repository.dart';

import 'fake_chat_reads_repository.dart';
import 'fake_chat_repository.dart';
import 'fake_device_location.dart';
import 'fake_events_repository.dart';
import 'fake_locations_repository.dart';
import 'fake_notifications.dart';
import 'fake_place_search_repository.dart';
import 'fake_polls_repository.dart';
import 'fake_profile_repository.dart';
import 'fake_tile_provider.dart';

const testUser = AuthUser(id: 'user-1', email: 'ana@example.com');

/// The web URL of the app in widget tests.
const testWebUrl = 'https://rumbo.test';

/// An in-memory [AuthRepository] for widget tests: starts with [user], lets
/// the test sign in and out with [emit], and records what the screens send.
///
/// `Fake` (from the test package) throws for any member not written here, so a test
/// that calls something unexpected fails loudly.
class FakeAuthRepository extends Fake implements AuthRepository {
  FakeAuthRepository({this._user});

  AuthUser? _user;
  final _changes = StreamController<AuthUser?>.broadcast();
  final _linkFailures = StreamController<AuthFailure>.broadcast();

  /// When set, the next sign-in or sign-up throws it.
  AuthFailure? failure;

  /// What sign-up returns; [SignUpResult.signedIn] also starts the session.
  SignUpResult signUpResult = SignUpResult.confirmationRequired;

  /// When set, sign-in and sign-up wait for it, to see the form submitting.
  Completer<void>? pending;

  /// The name and the arguments of the last call that sends something;
  /// `from` only when there is one.
  String? lastMethod;
  Map<String, String>? lastCall;

  void _record(String method, Map<String, String> arguments, String? from) {
    lastMethod = method;
    lastCall = {...arguments, 'from': ?from};
  }

  @override
  AuthUser? get currentUser => _user;

  @override
  Stream<AuthUser?> authStateChanges() => _changes.stream;

  @override
  Stream<AuthFailure> callbackFailures() => _linkFailures.stream;

  /// Simulates Supabase failing to exchange the code of an email link.
  void failLink() => _linkFailures.add(AuthFailure.invalidLink);

  @override
  Future<void> signIn({required String email, required String password}) async {
    _record('signIn', {'email': email, 'password': password}, null);
    await pending?.future;
    if (failure case final failure?) throw failure;
    emit(testUser);
  }

  @override
  Future<SignUpResult> signUp({
    required String email,
    required String password,
    required String displayName,
    String? from,
  }) async {
    _record('signUp', {
      'email': email,
      'password': password,
      'displayName': displayName,
    }, from);
    await pending?.future;
    if (failure case final failure?) throw failure;
    if (signUpResult == SignUpResult.signedIn) emit(testUser);
    return signUpResult;
  }

  @override
  Future<void> resendConfirmation({required String email, String? from}) async {
    _record('resendConfirmation', {'email': email}, from);
    if (failure case final failure?) throw failure;
  }

  @override
  Future<void> sendMagicLink({required String email, String? from}) async {
    _record('sendMagicLink', {'email': email}, from);
    await pending?.future;
    if (failure case final failure?) throw failure;
  }

  @override
  Future<void> sendPasswordReset({required String email}) async {
    _record('sendPasswordReset', {'email': email}, null);
    await pending?.future;
    if (failure case final failure?) throw failure;
  }

  @override
  Future<void> updatePassword(String password) async {
    _record('updatePassword', {'password': password}, null);
    await pending?.future;
    if (failure case final failure?) throw failure;
  }

  /// Whether the account was deleted.
  bool accountDeleted = false;

  @override
  Future<void> deleteAccount() async {
    _record('deleteAccount', {}, null);
    await pending?.future;
    if (failure case final failure?) throw failure;
    accountDeleted = true;
  }

  @override
  Future<void> signOut() async => emit(null);

  /// Simulates a sign-in (a user) or a sign-out (`null`).
  void emit(AuthUser? user) {
    _user = user;
    _changes.add(user);
  }

  Future<void> close() async {
    await _changes.close();
    await _linkFailures.close();
  }
}

/// The whole app, as in main.dart, with fakes instead of Supabase.
///
/// [overrides] replaces other providers, for example the photo gallery.
ProviderScope appWith(
  FakeAuthRepository repository, {
  FakeProfileRepository? profiles,
  FakeEventsRepository? events,
  FakePlaceSearchRepository? places,
  FakePollsRepository? polls,
  FakeLocationsRepository? locations,
  FakeChatRepository? chat,
  FakeChatReadsRepository? chatReads,
  FakeDeviceLocation? device,
  TripStatus? tripStatus,
  FakePushMessaging? push,
  FakePushDevicesRepository? pushDevices,
  FakeNotificationSettingsStore? notificationSettings,
  FakeNotificationsRepository? notifications,
  List<Override> overrides = const [],
}) => ProviderScope(
  retry: retryNetworkFailures,
  overrides: [
    authRepositoryProvider.overrideWithValue(repository),
    profileRepositoryProvider.overrideWithValue(
      profiles ?? FakeProfileRepository(),
    ),
    eventsRepositoryProvider.overrideWithValue(
      events ?? FakeEventsRepository(),
    ),
    // `flutter test` compiles no configuration.
    webUrlProvider.overrideWithValue(testWebUrl),
    // No test downloads map images.
    tileProviderFactoryProvider.overrideWithValue(FakeTileProvider.new),
    // No test searches places on the network.
    placeSearchRepositoryProvider.overrideWithValue(
      places ?? FakePlaceSearchRepository(),
    ),
    pollsRepositoryProvider.overrideWithValue(polls ?? FakePollsRepository()),
    locationsRepositoryProvider.overrideWithValue(
      locations ?? FakeLocationsRepository(),
    ),
    chatRepositoryProvider.overrideWithValue(chat ?? FakeChatRepository()),
    chatReadsRepositoryProvider.overrideWithValue(
      chatReads ?? FakeChatReadsRepository(),
    ),
    // No test reads the GPS.
    deviceLocationProvider.overrideWithValue(device ?? FakeDeviceLocation()),
    // Nor calls native code: the tests run as if on Android.
    tripStatusProvider.overrideWithValue(tripStatus ?? const NoTripStatus()),
    // No test contacts Firebase or writes on the device.
    pushMessagingProvider.overrideWithValue(push ?? FakePushMessaging()),
    pushDevicesRepositoryProvider.overrideWithValue(
      pushDevices ?? FakePushDevicesRepository(),
    ),
    notificationSettingsStoreProvider.overrideWithValue(
      notificationSettings ?? FakeNotificationSettingsStore(),
    ),
    notificationsRepositoryProvider.overrideWithValue(
      notifications ?? FakeNotificationsRepository(),
    ),
    ...overrides,
  ],
  child: const RumboApp(),
);

/// Starts the app with [repository] and opens [location], as if the user had
/// typed it in the browser. [settle] as in [goTo].
Future<void> pumpAppAt(
  WidgetTester tester,
  FakeAuthRepository repository, {
  String location = '/',
  FakeProfileRepository? profiles,
  FakeEventsRepository? events,
  FakePlaceSearchRepository? places,
  FakePollsRepository? polls,
  FakeLocationsRepository? locations,
  FakeChatRepository? chat,
  FakeChatReadsRepository? chatReads,
  FakeDeviceLocation? device,
  TripStatus? tripStatus,
  FakePushMessaging? push,
  FakePushDevicesRepository? pushDevices,
  FakeNotificationSettingsStore? notificationSettings,
  FakeNotificationsRepository? notifications,
  List<Override> overrides = const [],
  bool settle = true,
}) async {
  await tester.pumpWidget(
    appWith(
      repository,
      profiles: profiles,
      events: events,
      places: places,
      polls: polls,
      locations: locations,
      chat: chat,
      chatReads: chatReads,
      device: device,
      tripStatus: tripStatus,
      push: push,
      pushDevices: pushDevices,
      notificationSettings: notificationSettings,
      notifications: notifications,
      overrides: overrides,
    ),
  );
  await goTo(tester, location, settle: settle);
}

/// Navigates as if the user had typed [location] in the browser.
///
/// With [settle] false it only draws a couple of frames: needed on screens
/// with an animation that never ends, like a progress indicator.
Future<void> goTo(
  WidgetTester tester,
  String location, {
  bool settle = true,
}) async {
  _router(tester).go(location);
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump();
  }
}

/// The current location, including the query (for example `from`).
Uri currentLocation(WidgetTester tester) =>
    _router(tester).routerDelegate.currentConfiguration.uri;

GoRouter _router(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(RumboApp)))
        .read(routerProvider);
