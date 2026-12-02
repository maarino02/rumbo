/// Why reading or changing events failed.
enum EventFailure implements Exception {
  /// The database rejected the data (a `CHECK` constraint): for example, an
  /// event that ends before it starts.
  invalidData,

  /// The event does not exist or the user cannot see it. Row-Level Security
  /// does not tell these apart, on purpose.
  notFound,

  /// The server could not be reached.
  network,

  /// Any other error.
  unknown,
}
