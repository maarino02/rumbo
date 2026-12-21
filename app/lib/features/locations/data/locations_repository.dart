import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rumbo/core/data/realtime_changes.dart';
import 'package:rumbo/core/data/supabase_client_provider.dart';
import 'package:rumbo/features/locations/domain/live_location.dart';
import 'package:rumbo/features/locations/domain/location_failure.dart';
import 'package:rumbo/features/locations/domain/locations_change.dart';
import 'package:rumbo/features/locations/domain/on_the_way.dart';
import 'package:rumbo/features/locations/domain/travel_mode.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final locationsRepositoryProvider = Provider<LocationsRepository>(
  (ref) => LocationsRepository(ref.watch(supabaseClientProvider)),
);

/// Reads the live locations of an event and shares the one of the user.
///
/// Row-Level Security decides who sees and shares locations, and only while
/// the window of the event is open by the server clock (ADR-0002).
class LocationsRepository {
  LocationsRepository(this._client);

  final SupabaseClient _client;

  static const _columns =
      'id, user_id, lat, lng, accuracy_m, travel_mode, distance_m, eta_s, '
      'updated_at, arrived_at';

  /// The last position of each attendee who is sharing, in no particular
  /// order. Empty outside the window, except for the user's own row until it
  /// is deleted.
  Future<List<LiveLocation>> fetchLocations(String eventId) => _guard(() async {
    final rows = await _client
        .from('live_locations')
        .select(_columns)
        .eq('event_id', eventId);
    return rows.map(LiveLocation.fromJson).toList();
  });

  /// The changes to the locations of an event, as they happen, starting with
  /// [LocationsSubscribed]. See [realtimeChanges].
  Stream<LocationsChange> watchLocations(String eventId) => realtimeChanges(
    _client,
    channelName: 'locations:$eventId',
    tables: [
      TableChanges.inserts(
        'live_locations',
        column: 'event_id',
        value: eventId,
      ),
      TableChanges.updates(
        'live_locations',
        column: 'event_id',
        value: eventId,
      ),
      const TableChanges.deletes('live_locations'),
    ],
    subscribed: const LocationsSubscribed(),
    changeFrom: locationsChangeFrom,
  );

  /// Shares a position of the user, replacing the previous one, and returns
  /// the distance and time left to the event.
  ///
  /// It goes through the `update-location` Edge Function, which asks the
  /// route service: its key must never be in the app.
  Future<RouteEstimate> share({
    required String eventId,
    required double latitude,
    required double longitude,
    required double accuracyM,
    required TravelMode travelMode,
  }) => _guard(() async {
    final response = await _client.functions.invoke(
      'update-location',
      body: {
        'event_id': eventId,
        'lat': latitude,
        'lng': longitude,
        'accuracy_m': accuracyM,
        'travel_mode': travelMode.dbValue,
      },
    );
    return switch (response.data) {
      {'distance_m': final int? distanceM, 'eta_s': final int? etaS} => (
        distanceM: distanceM,
        eta: etaS == null ? null : Duration(seconds: etaS),
      ),
      _ => throw const FormatException('Unexpected answer of update-location'),
    };
  });

  /// Deletes the position of the user in an event, also once its window has
  /// closed. Does nothing if they are not sharing one.
  Future<void> stopSharing(String eventId) => _guard(
    // No filter by user: Row-Level Security only lets each user delete their
    // own row.
    () => _client.from('live_locations').delete().eq('event_id', eventId),
  );

  /// Marks the user as arrived at an event, from the last position they
  /// shared. Sharing another one clears the mark.
  Future<void> markArrived(String eventId) =>
      _guard(() => _client.rpc<void>('mark_arrived', params: {'eid': eventId}));

  /// Runs [action] and turns its errors into a [LocationFailure].
  Future<T> _guard<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on PostgrestException catch (error, stackTrace) {
      Error.throwWithStackTrace(_fromDatabase(error), stackTrace);
    } on FunctionsFetchException catch (_, stackTrace) {
      // Before FunctionException, which it extends: the first match wins, as
      // with `except` in Python. The request never reached the function.
      Error.throwWithStackTrace(LocationFailure.network, stackTrace);
    } on FunctionException catch (error, stackTrace) {
      Error.throwWithStackTrace(_fromFunction(error), stackTrace);
    } on FormatException catch (_, stackTrace) {
      // Something the app cannot read: not a network problem, although
      // FormatException is also an Exception.
      Error.throwWithStackTrace(LocationFailure.unknown, stackTrace);
    } on Exception catch (_, stackTrace) {
      // Anything else comes from the HTTP request itself.
      Error.throwWithStackTrace(LocationFailure.network, stackTrace);
    }
  }

  /// What a Realtime notice on `live_locations` means for the app.
  ///
  /// A notice it cannot read becomes [LocationsChanged]: loading the
  /// locations again is always correct, only slower.
  @visibleForTesting
  static LocationsChange locationsChangeFrom(PostgresChangePayload payload) {
    if (payload.eventType == PostgresChangeEvent.delete) {
      return switch (payload.oldRecord) {
        {'id': final String id} => LocationRemoved(id),
        _ => const LocationsChanged(),
      };
    }
    try {
      return LocationShared(LiveLocation.fromJson(payload.newRecord));
    } on FormatException {
      return const LocationsChanged();
    }
  }

  static LocationFailure _fromDatabase(PostgrestException error) =>
      switch (error.code) {
        // The three errors of mark_arrived(): the window is closed, no
        // position to mark, and too far from the place.
        '42501' => LocationFailure.cannotShare,
        'P0002' => LocationFailure.notSharing,
        '23514' => LocationFailure.tooFar,
        _ => LocationFailure.unknown,
      };

  static LocationFailure _fromFunction(FunctionException error) =>
      switch (error.details) {
        // The body and not only the status: a 403 of something in between is
        // not the database saying no.
        {'error': 'cannot_share'} => LocationFailure.cannotShare,
        _ => LocationFailure.unknown,
      };
}
