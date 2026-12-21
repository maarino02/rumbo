import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rumbo/core/clock_provider.dart';
import 'package:rumbo/features/auth/presentation/auth_state_provider.dart';
import 'package:rumbo/features/locations/data/device_location.dart';
import 'package:rumbo/features/locations/data/locations_repository.dart';
import 'package:rumbo/features/locations/domain/device_location_failure.dart';
import 'package:rumbo/features/locations/domain/device_position.dart';
import 'package:rumbo/features/locations/domain/live_location.dart';
import 'package:rumbo/features/locations/domain/location_failure.dart';
import 'package:rumbo/features/locations/domain/shared_position.dart';
import 'package:rumbo/features/locations/domain/sharing_state.dart';
import 'package:rumbo/features/locations/domain/travel_mode.dart';
import 'package:rumbo/features/locations/presentation/location_providers.dart';

/// Shares the position of the user on their way to an event.
///
/// Not `autoDispose` and not a family: it belongs to the app and not to a
/// screen, so it goes on when the user leaves the event screen, and there is
/// only one event at a time.
final sharingProvider = NotifierProvider<SharingNotifier, SharingState>(
  SharingNotifier.new,
);

class SharingNotifier extends Notifier<SharingState> {
  /// The shortest time between the start of two requests.
  static const minInterval = Duration(seconds: 20);

  /// The shortest distance from the last shared position worth sharing.
  static const minDistanceM = 30;

  /// How long signing out waits for the position to be deleted.
  static const signOutTimeout = Duration(seconds: 5);

  /// What is being shared, if anything. Each `start` creates a new one, so
  /// the code that resumes after an `await` can tell whether its session is
  /// still the current one.
  _Session? _session;

  /// The `stop` in progress, if any: starting again must wait for it, or it
  /// would delete the new position.
  Future<void>? _stopping;

  @override
  SharingState build() {
    ref.onDispose(() => _session?.close());
    return const SharingOff();
  }

  /// Starts sharing in an event, asking for permission if needed. If it was
  /// sharing in another one, it stops there first, and throws a
  /// [LocationFailure] if it cannot.
  ///
  /// The other problems, now or later, end in [SharingOff] with a reason.
  Future<void> start(String eventId, TravelMode travelMode) async {
    final previous = _session;
    if (previous != null &&
        previous.eventId == eventId &&
        previous.travelMode == travelMode) {
      return;
    }
    final session = _Session(eventId, travelMode);
    _session = session;
    _showPhase(session);
    previous?.close();
    try {
      // Otherwise they could arrive after the first request of this session.
      await _stopping?.catchError((_) {});
      await previous?.sending;
      if (previous != null && previous.eventId != eventId) {
        await ref
            .read(locationsRepositoryProvider)
            .stopSharing(previous.eventId);
      }
      if (!_isCurrent(session)) return;
      await ref.read(deviceLocationProvider).ensureAvailable();
    } on DeviceLocationFailure catch (failure) {
      if (_isCurrent(session)) _end(_reason(failure));
      return;
    } on LocationFailure {
      if (_isCurrent(session)) _end();
      rethrow;
    }
    if (!_isCurrent(session)) return;

    final background = ref.read(canShareInBackgroundProvider);
    session
      // Only where it cannot go on in the background: there, a hidden app
      // stops reading and sending, and starts again when it comes back.
      ..lifecycle = background
          ? null
          : AppLifecycleListener(
              // Hidden, not inactive: a system dialog on top of the app, such
              // as the one of the permission, also makes it inactive.
              onHide: () => _pause(session),
              onShow: () => _resume(session),
            )
      // On the container and not with `ref.listen`, here and for the row:
      // those pause when no screen watches this provider, and it must hear
      // when to stop also then.
      ..signedInUser = ref.container.listen(currentUserProvider, (_, user) {
        // Without `stopToSignOut`: the session expired, for example.
        if (user == null && _isCurrent(session)) _end();
      })
      ..ownRow = _listenToOwnRow(session)
      ..hidden =
          !background &&
          switch (WidgetsBinding.instance.lifecycleState) {
            AppLifecycleState.hidden || AppLifecycleState.paused => true,
            _ => false,
          };
    if (!session.hidden) _listenToDevice(session);
    _showPhase(session);
  }

  /// Stops sharing in an event and deletes the position, also if it was
  /// shared before the app was closed. Nothing more is read or sent from the
  /// first moment; throws a [LocationFailure] if the last position could not
  /// be deleted.
  Future<void> stop(String eventId) async {
    final stopping = _stopping = _stop(eventId);
    try {
      await stopping;
    } finally {
      if (identical(_stopping, stopping)) _stopping = null;
    }
  }

  Future<void> _stop(String eventId) async {
    final session = _session;
    if (session != null && session.eventId == eventId) {
      _end();
      // A request in progress would save the position again after deleting it.
      await session.sending;
    }
    await ref.read(locationsRepositoryProvider).stopSharing(eventId);
  }

  /// Stops sharing before the user signs out: afterwards they could not
  /// delete their position. It never fails nor takes long, because it must
  /// not keep anybody from signing out: if the position stays, it is deleted
  /// when the window of the event closes.
  Future<void> stopToSignOut() async {
    final session = _session;
    if (session == null) return;
    try {
      await stop(session.eventId).timeout(signOutTimeout);
    } on LocationFailure {
      // See above.
    } on TimeoutException {
      // See above.
    }
  }

  /// Marks the user as arrived at an event and stops reading the position;
  /// the last one stays until the window closes. Throws a [LocationFailure]
  /// if it cannot, and then goes on sharing.
  Future<void> markArrived(String eventId) async {
    final current = _session;
    final session = current?.eventId == eventId ? current : null;
    session?.arriving = true;
    try {
      // A request in progress would save a position after the mark, and a new
      // position clears it.
      await session?.sending;
      await ref.read(locationsRepositoryProvider).markArrived(eventId);
      if (session != null && _isCurrent(session)) _end();
    } finally {
      if (session != null) {
        session.arriving = false;
        _sendIfDue(session);
      }
    }
  }

  bool _isCurrent(_Session session) =>
      ref.mounted && identical(_session, session);

  void _end([SharingStopReason? reason]) {
    final session = _session;
    if (session == null) return;
    _session = null;
    session.close();
    state = reason == null
        ? const SharingOff()
        : SharingOff.because(reason, eventId: session.eventId);
  }

  void _showPhase(_Session session) {
    state = SharingOn(
      eventId: session.eventId,
      travelMode: session.travelMode,
      phase: switch (session) {
        _Session(hidden: true) => SharingPhase.paused,
        _Session(last: _?) => SharingPhase.sharing,
        _Session(positions: _?) => SharingPhase.locating,
        _ => SharingPhase.requesting,
      },
      last: session.last,
    );
  }

  void _pause(_Session session) {
    session.hidden = true;
    unawaited(session.positions?.cancel());
    session.positions = null;
    _showPhase(session);
  }

  void _resume(_Session session) {
    session.hidden = false;
    _listenToDevice(session);
    _showPhase(session);
    // One may have been waiting since before the pause.
    _sendIfDue(session);
  }

  void _listenToDevice(_Session session) {
    session.positions = ref
        .read(deviceLocationProvider)
        .positions(travelMode: session.travelMode)
        .listen(
          (position) {
            session.latest = position;
            _sendIfDue(session);
          },
          onError: (Object error) {
            if (error is DeviceLocationFailure) {
              unawaited(_stopFor(session, _reason(error)));
            }
          },
        );
  }

  /// Stops because the device no longer gives its position. Whoever turned it
  /// off does not want to be on the map, so the last position is deleted.
  Future<void> _stopFor(_Session session, SharingStopReason reason) async {
    if (!_isCurrent(session)) return;
    _end(reason);
    try {
      await stop(session.eventId);
    } on LocationFailure {
      // It stays until the window closes, and the user can still delete it.
    }
  }

  /// The server deletes the position of who can no longer share. Its notice
  /// says so without waiting for the next request, which may take long if
  /// they are not moving.
  ProviderSubscription<AsyncValue<List<LiveLocation>>> _listenToOwnRow(
    _Session session,
  ) {
    final provider = liveLocationsProvider(session.eventId);
    final userId = ref.read(currentUserProvider)?.id;
    LiveLocation? own(List<LiveLocation>? locations) =>
        locations?.where((l) => l.userId == userId).firstOrNull;

    // The list may still have a position that was deleted just before this
    // session started: its notice says nothing about this session. The row
    // counts once it changes.
    LiveLocation? old;
    var first = true;
    var shared = false;
    return ref.container.listen(provider, (_, next) {
      final row = own(next.value);
      if (first) {
        first = false;
        old = row;
      } else if (row != null) {
        shared = shared || row != old;
      } else if (shared && next.hasValue && _isCurrent(session)) {
        _end(SharingStopReason.notAllowed);
      }
    }, fireImmediately: true);
  }

  /// Sends the latest position if it is far enough from the last one shared
  /// and enough time has passed. If not, the position waits: the timer, or
  /// the end of the request in progress, calls this method again.
  void _sendIfDue(_Session session) {
    final latest = session.latest;
    final lastSent = session.last?.position;
    if (!_isCurrent(session) ||
        session.hidden ||
        session.arriving ||
        session.sending != null ||
        session.interval?.isActive == true ||
        latest == null ||
        lastSent != null && latest.metresTo(lastSent) < minDistanceM) {
      return;
    }
    session
      ..interval = Timer(minInterval, () => _sendIfDue(session))
      ..sending = _send(session, latest);
  }

  /// Never throws: whoever waits for it only wants to know that it ended.
  Future<void> _send(_Session session, DevicePosition position) async {
    LocationFailure? failure;
    try {
      final estimate = await ref
          .read(locationsRepositoryProvider)
          .share(
            eventId: session.eventId,
            latitude: position.latitude,
            longitude: position.longitude,
            accuracyM: position.accuracyM,
            travelMode: session.travelMode,
          );
      session.last = SharedPosition(
        position: position,
        estimate: estimate,
        updatedAt: ref.read(clockProvider)(),
      );
    } on LocationFailure catch (error) {
      failure = error;
    }
    session.sending = null;
    if (!_isCurrent(session)) return;
    if (failure == LocationFailure.cannotShare) {
      _end(SharingStopReason.notAllowed);
      return;
    }
    // After any other failure the position is still pending, and goes out
    // when the interval ends, or a newer one does.
    _showPhase(session);
    _sendIfDue(session);
  }

  static SharingStopReason _reason(DeviceLocationFailure failure) =>
      switch (failure) {
        DeviceLocationFailure.denied => SharingStopReason.permissionDenied,
        DeviceLocationFailure.deniedForever =>
          SharingStopReason.permissionDeniedForever,
        DeviceLocationFailure.disabled => SharingStopReason.locationDisabled,
      };
}

/// Everything that lives from a `start` until sharing stops.
class _Session {
  _Session(this.eventId, this.travelMode);

  final String eventId;
  final TravelMode travelMode;

  AppLifecycleListener? lifecycle;
  ProviderSubscription<Object?>? signedInUser;
  ProviderSubscription<Object?>? ownRow;
  StreamSubscription<DevicePosition>? positions;

  /// Active until the next request is allowed.
  Timer? interval;

  /// The request in progress, if any. It never fails.
  Future<void>? sending;

  /// The last position read, and the last one the server has.
  DevicePosition? latest;
  SharedPosition? last;

  bool hidden = false;

  /// Whether the user is saying that they have arrived.
  bool arriving = false;

  /// Turns the GPS off and forgets everything but the request in progress.
  void close() {
    lifecycle?.dispose();
    signedInUser?.close();
    ownRow?.close();
    interval?.cancel();
    unawaited(positions?.cancel());
  }
}
