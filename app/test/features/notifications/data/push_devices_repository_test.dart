import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rumbo/features/notifications/data/push_devices_repository.dart';
import 'package:rumbo/features/notifications/domain/notifications_failure.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  late List<http.Request> requests;
  late PushDevicesRepository repository;

  /// A real Supabase client whose HTTP requests go to [handler].
  void serve(Future<http.Response> Function(http.Request request) handler) {
    requests = [];
    final client = SupabaseClient(
      'http://supabase.test',
      'sb_publishable_test',
      postgrestOptions: const PostgrestClientOptions(retryEnabled: false),
      httpClient: MockClient((request) {
        requests.add(request);
        return handler(request);
      }),
    );
    addTearDown(client.dispose);
    repository = PushDevicesRepository(client);
  }

  test('register sends the id and the platform', () async {
    serve((request) async => http.Response('', 204, request: request));

    await repository.register('fid-1');

    expect(requests.single.url.path, '/rest/v1/rpc/register_device');
    expect(jsonDecode(requests.single.body), {
      'fid': 'fid-1',
      'platform': 'android',
    });
  });

  test('delete only deletes this device', () async {
    serve((request) async => http.Response('', 204, request: request));

    await repository.delete('fid-1');

    expect(requests.single.method, 'DELETE');
    expect(requests.single.url.path, '/rest/v1/push_devices');
    expect(requests.single.url.queryParameters, {
      'installation_id': 'eq.fid-1',
    });
  });

  test('translates a failed connection into network', () async {
    serve((_) async => throw http.ClientException('Connection refused'));

    await expectLater(
      repository.register('fid-1'),
      throwsA(NotificationsFailure.network),
    );
  });

  test('translates an error of the database into unknown', () async {
    serve(
      (request) async => http.Response(
        '{"code": "42501", "message": "denied"}',
        403,
        headers: {'content-type': 'application/json'},
        request: request,
      ),
    );

    await expectLater(
      repository.delete('fid-1'),
      throwsA(NotificationsFailure.unknown),
    );
  });
}
