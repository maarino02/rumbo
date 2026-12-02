/// Why reading or changing the profile failed.
enum ProfileFailure implements Exception {
  /// The name breaks the rules of the `display_name` check.
  invalidName,

  /// The photo is not a JPEG, PNG or WebP image.
  unsupportedImage,

  /// The photo is over the size limit of the `avatars` bucket.
  imageTooLarge,

  /// The server could not be reached.
  network,

  /// Any other error.
  unknown,
}
