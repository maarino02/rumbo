import 'package:flutter/foundation.dart';
import 'package:rumbo/features/places/domain/place.dart';

/// The dates of an event, both or neither: the database requires an end
/// whenever there is a start. `openEnded` says that nobody chose that end.
typedef EventDates = ({DateTime? startsAt, DateTime? endsAt, bool openEnded});

/// The dates of an event that has none yet.
const EventDates noDates = (startsAt: null, endsAt: null, openEnded: false);

/// What the organizer changed in an event: only these columns are sent.
///
/// `null` means "unchanged", so a value someone else wrote meanwhile (the
/// result of a poll, for example) is not overwritten with the one the form
/// loaded. That is why the dates and the place are records: they can also
/// be changed *to* nothing, which is not the same as not changing them.
/// `place: (value: null)` removes the place; `place: null` keeps it.
@immutable
class EventEdit {
  const EventEdit({this.title, this.description, this.dates, this.place});

  final String? title;

  /// An empty text clears the description.
  final String? description;

  /// They go together, so that a change never sends one without the others.
  final EventDates? dates;

  /// Name and coordinates go together, for the same reason.
  final ({Place? value})? place;

  /// Whether nothing changed: there is nothing to send.
  bool get isEmpty =>
      title == null && description == null && dates == null && place == null;

  // Records compare field by field, so dates and place need nothing else.
  @override
  bool operator ==(Object other) =>
      other is EventEdit &&
      other.title == title &&
      other.description == description &&
      other.dates == dates &&
      other.place == place;

  @override
  int get hashCode => Object.hash(title, description, dates, place);

  @override
  String toString() =>
      'EventEdit(title: $title, description: $description, dates: $dates, '
      'place: $place)';
}
