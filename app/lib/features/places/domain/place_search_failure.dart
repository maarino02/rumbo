/// Why a place search failed. A search that finds nothing is not a failure:
/// it returns an empty list.
enum PlaceSearchFailure implements Exception {
  /// The search service could not be reached, or took too long to answer.
  network,

  /// The search service refused the request because the app sent too many:
  /// Nominatim answers 429, or 403 when it blocks a client.
  rateLimited,

  /// Any other error, such as an answer the app does not understand.
  unknown,
}
