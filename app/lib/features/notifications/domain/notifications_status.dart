/// The notifications of the signed-in user on this device.
enum NotificationsStatus {
  /// This device cannot receive push notifications: iOS, or a browser without
  /// them.
  unsupported,

  /// The user has not been asked yet.
  notAsked,

  /// The user said no, or turned them off.
  off,

  /// The user wants them, but the system or the browser does not allow them.
  blocked,

  on,
}
