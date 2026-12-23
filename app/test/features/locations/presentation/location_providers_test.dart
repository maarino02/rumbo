import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/features/locations/data/locations_repository.dart';
import 'package:rumbo/features/locations/domain/live_location.dart';
import 'package:rumbo/features/locations/domain/location_failure.dart';
import 'package:rumbo/features/locations/domain/locations_change.dart';
import 'package:rumbo/features/locations/presentation/location_providers.dart';

import '../../../helpers/fake_locations_repository.dart';

void main() {
  // The notifiers listen to the app's lifecycle, which needs the binding.
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeLocationsRepository repository;
  late ProviderContainer container;
  late ProviderSubscription<AsyncValue<List<LiveLocation>>> subscription;

  final provider = liveLocationsProvider('event-1');
  final first = testLocation();
  final second = testLocation(id: 'location-2', userId: 'user-3');

  /// The position of [first], a minute later or earlier.
  LiveLocation moved({required int minutes}) => testLocation(
    latitude: 40.42,
    updatedAt: first.updatedAt.add(Duration(minutes: minutes)),
  );

  setUp(() {
    repository = FakeLocationsRepository();
    repository.locations['event-1'] = [first];
    container = ProviderContainer.test(
      retry: (_, _) => null,
      overrides: [locationsRepositoryProvider.overrideWithValue(repository)],
    );
    subscription = container.listen(provider, (_, _) {});
  });

  List<LiveLocation>? locations() => subscription.read().value;

  Future<void> emit(LocationsChange change) async {
    repository.emit(change);
    await pumpEventQueue();
  }

  test('adds the location of someone who starts sharing', () async {
    await container.read(provider.future);

    await emit(LocationShared(second));

    expect(locations(), [first, second]);
    expect(repository.fetches, 1, reason: 'the notice carries the whole row');
  });

  test('moves an attendee without touching the others', () async {
    repository.locations['event-1'] = [first, second];
    await container.read(provider.future);

    await emit(LocationShared(moved(minutes: 1)));

    expect(locations(), [moved(minutes: 1), second]);
    expect(repository.fetches, 1);
  });

  test('ignores a position older than the one it has', () async {
    await container.read(provider.future);

    await emit(LocationShared(moved(minutes: -1)));

    expect(locations(), [first]);
  });

  test('a notice that waited for the load does not bring back an older '
      'position', () async {
    repository.fetchPending = Completer();
    await pumpEventQueue();
    await emit(LocationShared(moved(minutes: -1)));
    repository.fetchPending!.complete();
    await pumpEventQueue();

    expect(locations(), [first]);
  });

  test('removes the location of someone who stops sharing', () async {
    repository.locations['event-1'] = [first, second];
    await container.read(provider.future);

    await emit(LocationRemoved(first.id));

    expect(locations(), [second]);
    expect(repository.fetches, 1);
  });

  test('a location removed in another event changes nothing', () async {
    await container.read(provider.future);
    final before = locations();

    await emit(const LocationRemoved('location-of-another-event'));

    expect(locations(), same(before));
    expect(repository.fetches, 1);
  });

  test('loads again when the connection comes back, or when it cannot read '
      'a notice', () async {
    await container.read(provider.future);

    repository.locations['event-1'] = [second];
    await emit(const LocationsSubscribed());
    expect(locations(), [second]);

    repository.locations['event-1'] = [];
    await emit(const LocationsChanged());
    expect(locations(), isEmpty);
    expect(repository.fetches, 3);
  });

  test('keeps the locations when loading again fails', () async {
    await container.read(provider.future);

    repository.failure = LocationFailure.network;
    await emit(const LocationsSubscribed());

    expect(locations(), [first]);
    expect(subscription.read().hasError, isFalse);
  });

  test('closes the subscription when nobody uses it', () async {
    await container.read(provider.future);
    expect(repository.subscriptions, 1);

    subscription.close();
    await pumpEventQueue();

    expect(repository.subscriptions, 0);
  });
}
