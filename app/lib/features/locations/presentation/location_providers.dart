import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rumbo/core/presentation/live_notifier.dart';
import 'package:rumbo/features/locations/data/locations_repository.dart';
import 'package:rumbo/features/locations/domain/live_location.dart';
import 'package:rumbo/features/locations/domain/locations_change.dart';

/// The last position of each attendee who is sharing theirs in an event, kept
/// up to date in real time.
final liveLocationsProvider = AsyncNotifierProvider.autoDispose
    .family<LiveLocationsNotifier, List<LiveLocation>, String>(
      LiveLocationsNotifier.new,
    );

class LiveLocationsNotifier
    extends LiveNotifier<List<LiveLocation>, LocationsChange> {
  LiveLocationsNotifier(this.eventId);

  final String eventId;

  @override
  Stream<LocationsChange> watchChanges() =>
      ref.watch(locationsRepositoryProvider).watchLocations(eventId);

  @override
  Future<List<LiveLocation>> fetch() =>
      ref.read(locationsRepositoryProvider).fetchLocations(eventId);

  @override
  bool isSubscribed(LocationsChange change) => change is LocationsSubscribed;

  @override
  List<LiveLocation>? apply(List<LiveLocation> data, LocationsChange change) {
    switch (change) {
      case LocationShared(:final location):
        final index = data.indexWhere((l) => l.id == location.id);
        if (index == -1) return [...data, location];
        final current = data[index];
        // The load may have read a newer position than a notice that was
        // waiting for it: nobody must jump back on the map.
        if (location == current ||
            location.updatedAt.isBefore(current.updatedAt)) {
          return data;
        }
        return [...data]..[index] = location;
      case LocationRemoved(:final locationId):
        // Most deletes are of other events: the list must stay the same.
        if (!data.any((l) => l.id == locationId)) return data;
        return [
          for (final location in data)
            if (location.id != locationId) location,
        ];
      case LocationsSubscribed() || LocationsChanged():
        return null;
    }
  }
}
