import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

/// Opens the photo gallery and returns the chosen photo, or `null` if the
/// user cancels.
///
/// A provider, so widget tests can replace the system gallery (which does
/// not exist in tests) with a function that returns some bytes.
final avatarPickerProvider = Provider<Future<Uint8List?> Function()>(
  (ref) => _pickFromGallery,
);

Future<Uint8List?> _pickFromGallery() async {
  // Resized on the device before uploading: a 12 MP photo becomes about
  // 512 x 512 px and some tens of KB. On the web, image_picker resizes it in a
  // canvas and keeps its format.
  final file = await ImagePicker().pickImage(
    source: ImageSource.gallery,
    maxWidth: 512,
    maxHeight: 512,
    imageQuality: 85,
  );
  return file?.readAsBytes();
}
