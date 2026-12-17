/// Why turning the notifications on or off failed.
enum NotificationsFailure implements Exception {
  /// The server, or Firebase, could not be reached.
  network,

  /// Any other error.
  unknown,
}
