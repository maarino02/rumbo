import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/features/events/domain/event.dart';
import 'package:rumbo/features/events/presentation/event_links.dart';
import 'package:rumbo/features/places/domain/place.dart';

import '../../../helpers/fake_events_repository.dart';

const _plaza = Place(
  name: 'Plaza Mayor',
  latitude: 40.4155,
  longitude: -3.7074,
);

void main() {
  group('directionsUrl', () {
    test('Apple Maps on an iPhone', () {
      expect(
        directionsUrl(_plaza, TargetPlatform.iOS).toString(),
        'https://maps.apple.com/?daddr=40.4155%2C-3.7074',
      );
    });

    test('Google Maps on Android, and on the web', () {
      expect(
        directionsUrl(_plaza, TargetPlatform.android).toString(),
        'https://www.google.com/maps/dir/?api=1&destination=40.4155%2C-3.7074',
      );
    });
  });

  group('calendarUrl', () {
    test('the event, in UTC, with its place and a link for members', () {
      final event = testEvent(
        startsAt: DateTime.utc(2027, 1, 15, 19),
        endsAt: DateTime.utc(2027, 1, 15, 22, 30),
        place: _plaza,
      );
      final url = calendarUrl(event, 'https://rumbo.test');

      expect(url.host, 'calendar.google.com');
      expect(url.path, '/calendar/render');
      expect(url.queryParameters, {
        'action': 'TEMPLATE',
        'text': 'Cena',
        'dates': '20270115T190000Z/20270115T223000Z',
        'details': 'https://rumbo.test/events/event-1',
        'location': 'Plaza Mayor',
      });
    });

    test('never the invitation: anyone who saw it could join', () {
      final url = calendarUrl(testEvent(), 'https://rumbo.test').toString();
      expect(url, isNot(contains('code-event-1')));
      expect(url, isNot(contains('invite')));
    });

    test('a local time is sent in UTC', () {
      final start = DateTime.utc(2027, 1, 15, 19);
      final event = testEvent(startsAt: start.toLocal());
      final url = calendarUrl(event, 'https://rumbo.test');
      expect(url.queryParameters['dates'], startsWith('20270115T190000Z/'));
    });

    test('without an end time, the usual two hours, not the eight kept', () {
      final event = testEvent(
        startsAt: DateTime.utc(2027, 1, 15, 19),
        openEnded: true,
      );
      final url = calendarUrl(event, 'https://rumbo.test');
      expect(url.queryParameters['dates'], '20270115T190000Z/20270115T210000Z');
    });

    test('the description goes before the link, and no place, no location', () {
      final event = Event(
        id: 'event-1',
        organizerId: 'user-1',
        title: 'Cena',
        inviteCode: 'code',
        description: 'Trae postre',
        startsAt: DateTime.utc(2027, 1, 15, 19),
        endsAt: DateTime.utc(2027, 1, 15, 21),
      );
      final url = calendarUrl(event, 'https://rumbo.test');
      expect(
        url.queryParameters['details'],
        'Trae postre\n\nhttps://rumbo.test/events/event-1',
      );
      expect(url.queryParameters.containsKey('location'), isFalse);
    });
  });
}
