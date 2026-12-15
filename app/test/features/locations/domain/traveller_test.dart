import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/features/events/domain/event_member.dart';
import 'package:rumbo/features/locations/domain/location_window.dart';
import 'package:rumbo/features/locations/domain/traveller.dart';
import 'package:rumbo/features/places/domain/place.dart';
import 'package:rumbo/features/profile/domain/profile.dart';

import '../../../helpers/fake_events_repository.dart';
import '../../../helpers/fake_locations_repository.dart';

EventMember _member(String userId, String name) => testMember(
  id: 'member-$userId',
  profile: Profile(
    id: userId,
    displayName: name,
    updatedAt: DateTime.utc(2026),
  ),
);

void main() {
  group('travellersByArrival', () {
    final members = [
      _member('a', 'Ana'),
      _member('b', 'Bea'),
      _member('c', 'Carla'),
      _member('d', 'Dani'),
    ];
    // testLocation is in the centre of Madrid: far from this place.
    const place = Place(latitude: 41, longitude: -3);
    final at19 = DateTime.utc(2027, 1, 15, 19);

    List<String> names(List<Traveller> travellers) => [
      for (final traveller in travellers) traveller.member.profile.displayName,
    ];

    test('arrived first, then by arrival time, then without one', () {
      final travellers = travellersByArrival(members, [
        testLocation(id: '1', userId: 'a', eta: null),
        testLocation(id: '2', userId: 'b', eta: const Duration(minutes: 30)),
        // Shared later, but arrives before Bea.
        testLocation(
          id: '3',
          userId: 'c',
          eta: const Duration(minutes: 5),
          updatedAt: at19.add(const Duration(minutes: 10)),
        ),
        testLocation(
          id: '4',
          userId: 'd',
          eta: const Duration(hours: 1),
          arrivedAt: at19,
        ),
      ], place);

      expect(names(travellers), ['Dani', 'Carla', 'Bea', 'Ana']);
    });

    test('by name when nothing else decides', () {
      final travellers = travellersByArrival(members, [
        testLocation(id: '1', userId: 'c', eta: null),
        testLocation(id: '2', userId: 'a', eta: null),
        testLocation(id: '3', userId: 'b', eta: null),
      ], place);

      expect(names(travellers), ['Ana', 'Bea', 'Carla']);
    });

    test('leaves out a location whose member is not known yet', () {
      final travellers = travellersByArrival(members, [
        testLocation(userId: 'stranger'),
      ], place);

      expect(travellers, isEmpty);
    });
  });

  group('LocationWindow', () {
    final start = DateTime.utc(2027, 1, 15, 19);
    final window = LocationWindow.of(
      testEvent(startsAt: start, endsAt: start.add(const Duration(hours: 2))),
    )!;

    test('opens one hour before the start', () {
      final opening = start.subtract(const Duration(hours: 1));

      expect(window.opensAt, opening);
      expect(
        window.isOpenAt(opening.subtract(const Duration(seconds: 1))),
        isFalse,
      );
      expect(window.isOpenAt(opening), isTrue);
    });

    test('closes one hour after the end, that moment left out', () {
      final closing = start.add(const Duration(hours: 3));

      expect(window.closesAt, closing);
      expect(
        window.isOpenAt(closing.subtract(const Duration(seconds: 1))),
        isTrue,
      );
      expect(window.isOpenAt(closing), isFalse);
      expect(window.isOverAt(closing), isTrue);
    });

    test('there is none without a date', () {
      expect(LocationWindow.of(testEvent(undated: true)), isNull);
    });
  });
}
