import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/features/locations/data/locations_repository.dart';
import 'package:rumbo/features/locations/domain/live_location.dart';
import 'package:rumbo/features/locations/domain/location_failure.dart';
import 'package:rumbo/features/locations/domain/locations_change.dart';
import 'package:rumbo/features/locations/domain/on_the_way.dart';
import 'package:rumbo/features/locations/domain/travel_mode.dart';

/// The position of `user-2`, in the centre of Madrid.
LiveLocation testLocation({
  String id = 'location-1',
  String userId = 'user-2',
  double latitude = 40.4168,
  double longitude = -3.7038,
  double accuracyM = 12,
  Duration? eta = const Duration(minutes: 10),
  DateTime? updatedAt,
  DateTime? arrivedAt,
}) => LiveLocation(
  id: id,
  userId: userId,
  latitude: latitude,
  longitude: longitude,
  accuracyM: accuracyM,
  travelMode: TravelMode.walking,
  // Both or none, as the route service gives them.
  distanceM: eta == null ? null : 850,
  eta: eta,
  updatedAt: updatedAt ?? DateTime.utc(2027, 1, 15, 19),
  arrivedAt: arrivedAt,
);

/// In-memory [LocationsRepository] for the tests of the providers and the
/// screens.
class FakeLocationsRepository extends Fake implements LocationsRepository {
  /// The locations of each event, by event id.
  final locations = <String, List<LiveLocation>>{};

  /// When set, reading the locations fails with it.
  LocationFailure? failure;

  /// When set, reading the locations waits for it.
  Completer<void>? fetchPending;

  /// How many times the locations were read.
  int fetches = 0;

  final _subscriptions = <StreamController<LocationsChange>>[];

  /// How many subscriptions are open.
  int get subscriptions => _subscriptions.length;

  /// Confirms every subscription at once, as the server usually does.
  @override
  Stream<LocationsChange> watchLocations(String eventId) {
    late final StreamController<LocationsChange> controller;
    controller = StreamController(
      onListen: () {
        _subscriptions.add(controller);
        controller.add(const LocationsSubscribed());
      },
      onCancel: () => _subscriptions.remove(controller),
    );
    return controller.stream;
  }

  /// Sends [change] to every open subscription, as Realtime would. It does
  /// not change [locations]: change them first if the test needs it.
  void emit(LocationsChange change) {
    for (final subscription in _subscriptions) {
      subscription.add(change);
    }
  }

  @override
  Future<List<LiveLocation>> fetchLocations(String eventId) async {
    fetches++;
    await fetchPending?.future;
    if (failure case final failure?) throw failure;
    return [...?locations[eventId]];
  }

  /// What was sent with [share], [stopSharing] and [markArrived], in order:
  /// `share 40.5`, `stop event-1` and `arrive event-1`.
  final sent = <String>[];

  /// The travel mode of every [share], in order.
  final travelModes = <TravelMode>[];

  /// What the route service says to the next [share].
  RouteEstimate estimate = (distanceM: null, eta: null);

  /// When set, [share] or [stopSharing] waits for it.
  Completer<void>? sharePending;
  Completer<void>? stopPending;

  /// When set, [share], [stopSharing] or [markArrived] fails with it.
  LocationFailure? shareFailure;
  LocationFailure? stopFailure;
  LocationFailure? arriveFailure;

  @override
  Future<RouteEstimate> share({
    required String eventId,
    required double latitude,
    required double longitude,
    required double accuracyM,
    required TravelMode travelMode,
  }) async {
    sent.add('share $latitude');
    travelModes.add(travelMode);
    await sharePending?.future;
    if (shareFailure case final failure?) throw failure;
    return estimate;
  }

  @override
  Future<void> stopSharing(String eventId) async {
    sent.add('stop $eventId');
    await stopPending?.future;
    if (stopFailure case final failure?) throw failure;
  }

  @override
  Future<void> markArrived(String eventId) async {
    sent.add('arrive $eventId');
    if (arriveFailure case final failure?) throw failure;
  }
}
