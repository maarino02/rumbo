import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/features/events/domain/event_edit.dart';
import 'package:rumbo/features/places/domain/place.dart';

void main() {
  group('EventEdit', () {
    test('is empty only when nothing changes', () {
      expect(const EventEdit().isEmpty, isTrue);
      expect(const EventEdit(title: 'Cena').isEmpty, isFalse);
      expect(const EventEdit(description: '').isEmpty, isFalse);
      // Clearing is a change, unlike not touching.
      expect(
        const EventEdit(dates: (startsAt: null, endsAt: null)).isEmpty,
        isFalse,
      );
      expect(const EventEdit(place: (value: null)).isEmpty, isFalse);
    });

    test('compares the dates and the place by value', () {
      EventEdit edit() => EventEdit(
        dates: (
          startsAt: DateTime.utc(2099, 1, 15, 19),
          endsAt: DateTime.utc(2099, 1, 15, 21),
        ),
        place: (value: const Place(name: 'Sol')),
      );

      expect(edit(), edit());
      expect(edit().hashCode, edit().hashCode);
      expect(
        edit(),
        isNot(const EventEdit(place: (value: Place(name: 'Sol')))),
      );
    });
  });
}
