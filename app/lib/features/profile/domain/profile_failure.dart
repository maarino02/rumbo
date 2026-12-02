/// Why reading or changing the profile failed.
enum ProfileFailure implements Exception {
  /// The name breaks the rules of the `display_name` check.
  invalidName,

  /// The server could not be reached.
  network,

  /// Any other error.
  unknown,
}
