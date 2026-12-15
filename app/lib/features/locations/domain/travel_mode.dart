/// How an attendee travels to the event: the `travel_mode` column of
/// `live_locations`. The arrival time is computed for this mode.
enum TravelMode {
  walking('walking'),
  cycling('cycling'),
  driving('driving');

  const TravelMode(this.dbValue);

  /// The value stored in the database.
  final String dbValue;

  /// Throws a [FormatException] for a value the app does not know.
  static TravelMode fromDb(String value) => values.firstWhere(
    (mode) => mode.dbValue == value,
    orElse: () => throw FormatException('Unknown travel mode: $value'),
  );
}
