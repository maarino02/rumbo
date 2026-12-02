import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/features/profile/domain/avatar_image.dart';

Uint8List _bytes(List<int> values) => Uint8List.fromList(values);

void main() {
  test('recognizes JPEG, PNG and WebP by their first bytes', () {
    expect(avatarContentType(_bytes([0xFF, 0xD8, 0xFF, 0xE0])), 'image/jpeg');
    expect(
      avatarContentType(
        _bytes([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0]),
      ),
      'image/png',
    );
    expect(
      avatarContentType(
        _bytes([...utf8.encode('RIFF'), 1, 2, 3, 4, ...utf8.encode('WEBP')]),
      ),
      'image/webp',
    );
  });

  test('rejects other formats and files too short to tell', () {
    expect(avatarContentType(_bytes(utf8.encode('GIF89a'))), isNull);
    // HEIC, the default format of iPhone photos: "....ftypheic".
    expect(
      avatarContentType(_bytes([0, 0, 0, 24, ...utf8.encode('ftypheic')])),
      isNull,
    );
    // A RIFF file that is not WebP (for example, a WAV sound).
    expect(
      avatarContentType(
        _bytes([...utf8.encode('RIFF'), 1, 2, 3, 4, ...utf8.encode('WAVE')]),
      ),
      isNull,
    );
    expect(avatarContentType(_bytes([0xFF, 0xD8])), isNull);
    expect(avatarContentType(Uint8List(0)), isNull);
  });
}
