import 'dart:typed_data';

/// The same limit as the `avatars` bucket. The app resizes photos to 512 px,
/// which leaves them far below it.
const maxAvatarBytes = 1024 * 1024;

/// The MIME type of an image, read from its first bytes (its "magic number"),
/// or `null` if it is not a type the `avatars` bucket accepts.
///
/// The bytes are more reliable than the file name or what the platform says:
/// a photo picked on iOS can be HEIC, and on the web the name can be anything.
String? avatarContentType(Uint8List bytes) {
  bool startsWith(List<int> signature, [int offset = 0]) {
    if (bytes.length < offset + signature.length) return false;
    for (var i = 0; i < signature.length; i++) {
      if (bytes[offset + i] != signature[i]) return false;
    }
    return true;
  }

  if (startsWith(const [0xFF, 0xD8, 0xFF])) return 'image/jpeg';
  if (startsWith(const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])) {
    return 'image/png';
  }
  // "RIFF", 4 bytes of size, "WEBP".
  if (startsWith(const [0x52, 0x49, 0x46, 0x46]) &&
      startsWith(const [0x57, 0x45, 0x42, 0x50], 8)) {
    return 'image/webp';
  }
  return null;
}
