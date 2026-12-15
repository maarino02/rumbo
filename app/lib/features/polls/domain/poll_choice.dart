import 'package:flutter/foundation.dart';
import 'package:rumbo/features/events/domain/event.dart';
import 'package:rumbo/features/places/domain/place.dart';
import 'package:rumbo/features/polls/domain/poll_kind.dart';

/// What an option of a poll proposes: a date or a place.
///
/// `sealed`: the only subclasses are the ones in this file, so a `switch` over
/// a [PollChoice] must handle [DateChoice] and [PlaceChoice], and the compiler
/// reports one that forgets a case. Like a union type in TypeScript.
@immutable
sealed class PollChoice {
  const PollChoice();

  /// Reads the choice of an option row of a poll of [kind]: the dates for a
  /// date poll, the place for a place poll.
  factory PollChoice.fromJson(PollKind kind, Map<String, dynamic> json) =>
      switch (kind) {
        PollKind.date => DateChoice(
          startsAt: DateTime.parse(json['starts_at'] as String),
          endsAt: DateTime.parse(json['ends_at'] as String),
          openEnded: json['open_ended'] as bool,
        ),
        PollKind.place => PlaceChoice(
          Place(
            name: json['place_name'] as String?,
            // JSON has a single number type: 40 arrives as an int.
            latitude: (json['place_lat'] as num?)?.toDouble(),
            longitude: (json['place_lng'] as num?)?.toDouble(),
          ),
        ),
      };

  /// The kind of poll this choice belongs in.
  PollKind get kind;

  /// The option as `create_poll()` expects it, dates in UTC.
  Map<String, Object?> toJson();
}

/// A proposed date: start and end, as an event has.
final class DateChoice extends PollChoice {
  DateChoice({
    required this.startsAt,
    required this.endsAt,
    this.openEnded = false,
  }) : assert(endsAt.isAfter(startsAt), 'A date option ends after it starts');

  /// In UTC when read from the database; converted to local time only to
  /// show it.
  final DateTime startsAt;
  final DateTime endsAt;

  /// Without an end time, as [Event.openEnded].
  final bool openEnded;

  @override
  PollKind get kind => PollKind.date;

  @override
  Map<String, Object?> toJson() => {
    'starts_at': startsAt.toUtc().toIso8601String(),
    'ends_at': endsAt.toUtc().toIso8601String(),
    'open_ended': openEnded,
  };

  @override
  bool operator ==(Object other) =>
      other is DateChoice &&
      other.startsAt.isAtSameMomentAs(startsAt) &&
      other.endsAt.isAtSameMomentAs(endsAt) &&
      other.openEnded == openEnded;

  @override
  int get hashCode => Object.hash(
    startsAt.millisecondsSinceEpoch,
    endsAt.millisecondsSinceEpoch,
    openEnded,
  );

  @override
  String toString() => 'DateChoice($startsAt - $endsAt, openEnded: $openEnded)';
}

/// A proposed place: a name, a point or both.
final class PlaceChoice extends PollChoice {
  const PlaceChoice(this.place);

  final Place place;

  @override
  PollKind get kind => PollKind.place;

  @override
  Map<String, Object?> toJson() => {
    'place_name': place.name,
    'place_lat': place.latitude,
    'place_lng': place.longitude,
  };

  @override
  bool operator ==(Object other) =>
      other is PlaceChoice && other.place == place;

  @override
  int get hashCode => place.hashCode;

  @override
  String toString() => 'PlaceChoice($place)';
}
