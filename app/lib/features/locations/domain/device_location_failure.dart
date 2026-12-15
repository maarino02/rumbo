/// Why the position of the device cannot be read.
enum DeviceLocationFailure implements Exception {
  /// The user did not give the permission, but can be asked again.
  denied,

  /// The user did not give the permission and the system will not ask again:
  /// only the settings of the app (or of the browser) can change it.
  deniedForever,

  /// Location is turned off for the whole device.
  disabled,
}
