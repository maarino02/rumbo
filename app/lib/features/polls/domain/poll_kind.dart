/// What a poll decides: the `kind` column of `polls`.
enum PollKind {
  date('date'),
  place('place');

  const PollKind(this.dbValue);

  /// The value stored in the database.
  final String dbValue;

  /// Throws a [FormatException] for a value the app does not know.
  static PollKind fromDb(String value) => values.firstWhere(
    (kind) => kind.dbValue == value,
    orElse: () => throw FormatException('Unknown poll kind: $value'),
  );
}
