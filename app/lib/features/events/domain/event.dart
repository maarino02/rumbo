import 'package:flutter/foundation.dart';
import 'package:rumbo/features/places/domain/place.dart';

/// A meetup: a row of `events`.
@immutable
class Event {
  const Event({
    required this.id,
    required this.organizerId,
    required this.title,
    required this.inviteCode,
    this.description,
    this.startsAt,
    this.endsAt,
    this.openEnded = false,
    this.place,
  }) : assert(
         (startsAt == null) == (endsAt == null),
         'Start and end go together',
       ),
       assert(!openEnded || startsAt != null, 'Open ended needs a start');

  /// Builds an event from a row as PostgREST returns it.
  factory Event.fromJson(Map<String, dynamic> json) {
    final placeName = json['place_name'] as String?;
    // JSON has a single number type: a coordinate like 40 arrives as an int,
    // so `as double?` would fail. num covers both.
    final latitude = (json['place_lat'] as num?)?.toDouble();
    final longitude = (json['place_lng'] as num?)?.toDouble();
    return Event(
      id: json['id'] as String,
      organizerId: json['organizer_id'] as String,
      title: json['title'] as String,
      inviteCode: json['invite_code'] as String,
      description: json['description'] as String?,
      startsAt: _parseDate(json['starts_at']),
      endsAt: _parseDate(json['ends_at']),
      openEnded: json['open_ended'] as bool,
      place: placeName == null && latitude == null
          ? null
          : Place(name: placeName, latitude: latitude, longitude: longitude),
    );
  }

  final String id;
  final String organizerId;
  final String title;

  /// The code of the invitation link. Every member can read it.
  final String inviteCode;
  final String? description;

  /// In UTC, as stored. Converted to local time only to show it. Both are
  /// `null` while a poll decides the date (phase 4).
  final DateTime? startsAt;
  final DateTime? endsAt;

  /// Nobody chose an end time: [endsAt] is only the limit of the location
  /// window, and it is not shown.
  final bool openEnded;
  final Place? place;

  /// `timestamptz` values arrive as ISO 8601 with an offset, so the result is
  /// a UTC DateTime.
  static DateTime? _parseDate(Object? value) =>
      value == null ? null : DateTime.parse(value as String);

  @override
  bool operator ==(Object other) =>
      other is Event &&
      other.id == id &&
      other.organizerId == organizerId &&
      other.title == title &&
      other.inviteCode == inviteCode &&
      other.description == description &&
      other.startsAt == startsAt &&
      other.endsAt == endsAt &&
      other.openEnded == openEnded &&
      other.place == place;

  @override
  int get hashCode => Object.hash(
    id,
    organizerId,
    title,
    inviteCode,
    description,
    startsAt,
    endsAt,
    openEnded,
    place,
  );

  @override
  String toString() =>
      'Event(id: $id, title: $title, startsAt: $startsAt, endsAt: $endsAt, '
      'openEnded: $openEnded, place: $place)';
}
