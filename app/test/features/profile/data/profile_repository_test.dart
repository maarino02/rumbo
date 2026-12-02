import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rumbo/features/profile/data/profile_repository.dart';
import 'package:rumbo/features/profile/domain/profile.dart';
import 'package:rumbo/features/profile/domain/profile_failure.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _url = 'http://supabase.test';
const _userId = '11111111-1111-1111-1111-111111111111';
const _row = {
  'id': _userId,
  'display_name': 'Ana',
  'avatar_path': null,
  'updated_at': '2026-12-02T10:00:00+00:00',
};

/// The smallest valid JPEG header: enough for the format check.
final _jpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 0, 0]);

/// A JSON response to [request]. The SDK reads the request back from the
/// response, as a real HTTP client provides it.
http.Response _json(http.Request request, Object body, [int status = 200]) =>
    http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
      request: request,
    );

void main() {
  // Every request the repository makes, in order.
  late List<http.Request> requests;
  late SupabaseClient client;
  late ProfileRepository repository;

  /// A real Supabase client whose HTTP requests go to [handler] instead of
  /// the network: the test sees exactly what the SDK would send.
  void serve(Future<http.Response> Function(http.Request request) handler) {
    requests = [];
    client = SupabaseClient(
      _url,
      'sb_publishable_test',
      // No automatic retries: they only make the failure tests slow.
      postgrestOptions: const PostgrestClientOptions(retryEnabled: false),
      storageOptions: const StorageClientOptions(retryAttempts: 0),
      httpClient: MockClient((request) {
        requests.add(request);
        return handler(request);
      }),
    );
    repository = ProfileRepository(client);
  }

  tearDown(() => client.dispose());

  group('fetch and rename', () {
    test('reads the row of the user with the listed columns', () async {
      serve((request) async => _json(request, _row));

      final profile = await repository.fetch(_userId);

      expect(profile.displayName, 'Ana');
      final request = requests.single;
      expect(request.method, 'GET');
      expect(request.url.path, '/rest/v1/profiles');
      expect(request.url.queryParameters, {
        'select': 'id,display_name,avatar_path,updated_at',
        'id': 'eq.$_userId',
      });
    });

    test('sends only the trimmed name', () async {
      serve(
        (request) async =>
            _json(request, {..._row, 'display_name': 'Ana María'}),
      );

      final profile = await repository.rename(_userId, ' Ana María ');

      expect(profile.displayName, 'Ana María');
      final request = requests.single;
      expect(request.method, 'PATCH');
      expect(jsonDecode(request.body), {'display_name': 'Ana María'});
    });

    test('translates a check violation into invalidName', () {
      serve(
        (request) async => _json(request, {
          'code': '23514',
          'message': 'violates check constraint',
        }, 400),
      );

      expect(
        repository.rename(_userId, 'x'),
        throwsA(ProfileFailure.invalidName),
      );
    });

    test('translates a failed connection into network', () {
      serve((_) async => throw http.ClientException('Connection refused'));

      expect(repository.fetch(_userId), throwsA(ProfileFailure.network));
    });
  });

  group('avatar', () {
    test(
      'uploads the photo to the user path and points the profile to it',
      () async {
        serve(
          (request) async => request.url.path.startsWith('/storage')
              ? _json(request, {'Key': 'avatars/$_userId/avatar'})
              : _json(request, {..._row, 'avatar_path': '$_userId/avatar'}),
        );

        final profile = await repository.uploadAvatar(_userId, _jpeg);

        expect(profile.avatarPath, '$_userId/avatar');
        final [upload, update] = requests;
        expect(upload.method, 'POST');
        expect(upload.url.path, '/storage/v1/object/avatars/$_userId/avatar');
        expect(upload.headers['x-upsert'], 'true');
        expect(update.method, 'PATCH');
        expect(jsonDecode(update.body), {'avatar_path': '$_userId/avatar'});
      },
    );

    test('rejects a file that is not a supported image without sending it', () {
      serve((request) async => _json(request, {}));

      expect(
        repository.uploadAvatar(
          _userId,
          Uint8List.fromList(utf8.encode('GIF89a')),
        ),
        throwsA(ProfileFailure.unsupportedImage),
      );
      expect(requests, isEmpty);
    });

    test('rejects a photo over 1 MiB without sending it', () {
      serve((request) async => _json(request, {}));
      final big = Uint8List(1024 * 1024 + 1)..setAll(0, _jpeg);

      expect(
        repository.uploadAvatar(_userId, big),
        throwsA(ProfileFailure.imageTooLarge),
      );
      expect(requests, isEmpty);
    });

    test(
      'removes the photo from the profile first and then the file',
      () async {
        serve(
          (request) async => request.url.path.startsWith('/storage')
              ? _json(request, <Object>[])
              : _json(request, _row),
        );

        final profile = await repository.removeAvatar(_userId);

        expect(profile.avatarPath, isNull);
        final [update, delete] = requests;
        expect(update.method, 'PATCH');
        expect(jsonDecode(update.body), {'avatar_path': null});
        expect(delete.method, 'DELETE');
        expect(delete.url.path, '/storage/v1/object/avatars');
        expect(jsonDecode(delete.body), {
          'prefixes': ['$_userId/avatar'],
        });
      },
    );

    test('a failed file deletion does not undo the removal', () async {
      serve(
        (request) async => request.url.path.startsWith('/storage')
            ? _json(request, {'statusCode': '500', 'message': 'oops'}, 500)
            : _json(request, _row),
      );

      final Profile profile = await repository.removeAvatar(_userId);

      expect(profile.avatarPath, isNull);
    });

    test('asks for a signed URL that lasts a day', () async {
      serve(
        (request) async => _json(request, {
          'signedURL': '/object/sign/avatars/$_userId/avatar?token=abc',
        }),
      );

      final url = await repository.avatarUrl('$_userId/avatar');

      expect(
        url,
        '$_url/storage/v1/object/sign/avatars/$_userId/avatar?token=abc',
      );
      final request = requests.single;
      expect(
        request.url.path,
        '/storage/v1/object/sign/avatars/$_userId/avatar',
      );
      expect(jsonDecode(request.body), {'expiresIn': 86400});
    });
  });
}
