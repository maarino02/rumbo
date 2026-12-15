import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/features/events/domain/event_preview.dart';

void main() {
  test('reads an event without date or place', () {
    final preview = EventPreview.fromJson({
      'title': 'Cena',
      'starts_at': null,
      'ends_at': null,
      'open_ended': false,
      'place_name': null,
      'organizer_name': 'Ana',
      'is_member': true,
    });

    expect(preview.title, 'Cena');
    expect(preview.startsAt, isNull);
    expect(preview.endsAt, isNull);
    expect(preview.placeName, isNull);
    expect(preview.isMember, isTrue);
    expect(preview.openEnded, isFalse);
  });

  test('reads an event without an end time', () {
    final preview = EventPreview.fromJson({
      'title': 'Fiesta',
      'starts_at': '2027-01-15T19:00:00+00:00',
      'ends_at': '2027-01-16T03:00:00+00:00',
      'open_ended': true,
      'place_name': null,
      'organizer_name': 'Ana',
      'is_member': false,
    });

    expect(preview.openEnded, isTrue);
  });
}
