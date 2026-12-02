/// The role of a member in an event: the `role` column of `event_members`.
enum MemberRole {
  organizer('organizer'),
  attendee('attendee');

  const MemberRole(this.dbValue);

  /// The value stored in the database.
  final String dbValue;

  /// Throws a [FormatException] for a value the app does not know, instead of
  /// guessing a role.
  static MemberRole fromDb(String value) => values.firstWhere(
    (role) => role.dbValue == value,
    orElse: () => throw FormatException('Unknown member role: $value'),
  );
}
