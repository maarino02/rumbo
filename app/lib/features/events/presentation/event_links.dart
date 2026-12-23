import 'package:flutter/foundation.dart';
import 'package:rumbo/features/events/domain/event.dart';
import 'package:rumbo/features/events/domain/event_length.dart';
import 'package:rumbo/features/places/domain/place.dart';

/// The route to [place] from where the user is, in the maps that come with
/// the device: Apple Maps on an iPhone, Google Maps elsewhere (Android and
/// the web). Both are plain https links: they open the app if it is there,
/// and the web page if not.
Uri directionsUrl(Place place, TargetPlatform platform) {
  assert(place.hasCoordinates, 'A route needs coordinates');
  final destination = '${place.latitude},${place.longitude}';
  return switch (platform) {
    TargetPlatform.iOS => Uri.https('maps.apple.com', '/', {
      'daddr': destination,
    }),
    _ => Uri.https('www.google.com', '/maps/dir/', {
      'api': '1',
      'destination': destination,
    }),
  };
}

/// A form of Google Calendar with [event] filled in, for the user to save it.
///
/// The link to the event works only for its members, unlike the invitation,
/// which would let anyone who sees the calendar join. Without an end time the
/// calendar shows the usual length, not the hours the app keeps for it.
Uri calendarUrl(Event event, String webUrl) {
  final startsAt = event.startsAt;
  assert(startsAt != null, 'A calendar needs a date');
  final endsAt = event.openEnded || event.endsAt == null
      ? startsAt!.add(defaultEventLength)
      : event.endsAt!;
  final link = '$webUrl/events/${event.id}';
  final description = event.description;
  return Uri.https('calendar.google.com', '/calendar/render', {
    'action': 'TEMPLATE',
    'text': event.title,
    'dates': '${_calendarTime(startsAt!)}/${_calendarTime(endsAt)}',
    'details': description == null ? link : '$description\n\n$link',
    'location': ?event.place?.name,
  });
}

/// A time as Google Calendar reads it: in UTC, without separators, and with Z
/// at the end, as 20270115T190000Z.
String _calendarTime(DateTime time) {
  String two(int n) => n.toString().padLeft(2, '0');
  final utc = time.toUtc();
  return '${utc.year}${two(utc.month)}${two(utc.day)}'
      'T${two(utc.hour)}${two(utc.minute)}${two(utc.second)}Z';
}
