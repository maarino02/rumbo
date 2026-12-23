import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rumbo/features/chat/data/chat_reads_repository.dart';
import 'package:rumbo/features/chat/domain/chat_failure.dart';
import 'package:rumbo/features/chat/domain/chat_unread.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

http.Response _json(http.Request request, Object? body, [int status = 200]) =>
    http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
      request: request,
    );

void main() {
  late List<http.Request> requests;
  late ChatReadsRepository repository;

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
    repository = ChatReadsRepository(client);
  }

  test('unreadCounts reads how each chat stands, by event', () async {
    serve(
      (request) async => _json(request, [
        {'event_id': 'event-1', 'unread': 3, 'muted': false},
        {'event_id': 'event-2', 'unread': 0, 'muted': true},
      ]),
    );

    expect(await repository.unreadCounts(), {
      'event-1': const ChatUnread(unread: 3, muted: false),
      'event-2': const ChatUnread(unread: 0, muted: true),
    });
    expect(requests.single.url.path, '/rest/v1/rpc/chat_unread_counts');
  });

  test('markRead sends the event and the message', () async {
    serve((request) async => _json(request, null));

    await repository.markRead('event-1', 42);

    expect(requests.single.url.path, '/rest/v1/rpc/mark_chat_read');
    expect(jsonDecode(requests.single.body), {'eid': 'event-1', 'up_to': 42});
  });

  test('setMuted sends the event and what the user chose', () async {
    serve((request) async => _json(request, null));

    await repository.setMuted('event-1', muted: true);

    expect(requests.single.url.path, '/rest/v1/rpc/set_chat_muted');
    expect(jsonDecode(requests.single.body), {'eid': 'event-1', 'mute': true});
  });

  test('someone who is not a member gets notMember', () async {
    serve(
      (request) async => _json(request, {
        'code': '42501',
        'message': 'new row violates row-level security policy',
      }, 403),
    );

    await expectLater(
      repository.markRead('event-1', 42),
      throwsA(ChatFailure.notMember),
    );
  });

  test('a row it cannot read is unknown', () async {
    serve(
      (request) async => _json(request, [
        {'event_id': 'event-1'},
      ]),
    );

    await expectLater(repository.unreadCounts(), throwsA(ChatFailure.unknown));
  });

  test('without connection, network', () async {
    serve((request) async => throw const SocketException('offline'));

    await expectLater(repository.unreadCounts(), throwsA(ChatFailure.network));
  });
}
