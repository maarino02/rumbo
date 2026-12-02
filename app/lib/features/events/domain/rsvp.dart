/// A member's answer to "are you going?": the `rsvp` column of
/// `event_members`. A member who has not answered has no [Rsvp] (`null`).
enum Rsvp {
  going('going'),
  notGoing('not_going'),
  maybe('maybe');

  const Rsvp(this.dbValue);

  /// The value stored in the database.
  final String dbValue;

  /// Throws a [FormatException] for a value the app does not know.
  static Rsvp fromDb(String value) => values.firstWhere(
    (rsvp) => rsvp.dbValue == value,
    orElse: () => throw FormatException('Unknown RSVP: $value'),
  );
}
