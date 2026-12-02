import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/features/events/domain/event_preview.dart';

void main() {
  test('reads an event without date or place', () {
    final preview = EventPreview.fromJson({
      'title': 'Cena',
      'starts_at': null,
      'ends_at': null,
      'place_name': null,
      'organizer_name': 'Ana',
      'is_member': true,
    });

    expect(preview.title, 'Cena');
    expect(preview.startsAt, isNull);
    expect(preview.endsAt, isNull);
    expect(preview.placeName, isNull);
    expect(preview.isMember, isTrue);
  });
}
