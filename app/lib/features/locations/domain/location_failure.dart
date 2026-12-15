/// Why reading or sharing live locations failed.
enum LocationFailure implements Exception {
  /// The database does not take positions of the user in this event: its
  /// window is closed, they answered "not going" or they are no longer a
  /// member. Trying again does not help.
  cannotShare,

  /// The user wants to mark their arrival without sharing a position.
  notSharing,

  /// The user wants to mark their arrival and their last position is too far
  /// from the place, or the event has no place on the map.
  tooFar,

  /// The server could not be reached.
  network,

  /// Any other error.
  unknown,
}
