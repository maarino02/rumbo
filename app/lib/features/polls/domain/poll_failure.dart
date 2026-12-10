/// Why reading or changing polls failed.
enum PollFailure implements Exception {
  /// The poll is closed, or its time is up: the database no longer takes
  /// votes for it.
  closed,

  /// The poll does not exist or the user cannot see it. Row-Level Security
  /// does not tell these apart, on purpose.
  notFound,

  /// The database rejected the poll: for example, a date option that starts
  /// before the poll closes, or an event that already has what the poll
  /// would decide.
  invalidData,

  /// The server could not be reached.
  network,

  /// Any other error.
  unknown,
}
