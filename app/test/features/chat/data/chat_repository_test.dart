import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rumbo/features/chat/data/chat_repository.dart';
import 'package:rumbo/features/chat/domain/chat_failure.dart';
import 'package:rumbo/features/chat/domain/message.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _eventId = 'eeeeeeee-0000-0000-0000-000000000001';

/// The SDK removes the spaces of the select string.
const _select = 'id,user_id,body,created_at';

Map<String, dynamic> _row(int id) => {
  'id': id,
  'user_id': 'user-2',
  'body': 'Mensaje $id',
  'created_at': '2027-01-15T19:00:00+00:00',
};

/// Rows as the server sends them, newest first.
List<Map<String, dynamic>> _rows({required int from, required int count}) => [
  for (var id = from; id > from - count; id--) _row(id),
];

/// A JSON response to [request]. The SDK reads the request back from the
/// response, as a real HTTP client provides it.
http.Response _json(http.Request request, Object? body, [int status = 200]) =>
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
  late ChatRepository repository;

  /// A real Supabase client whose HTTP requests go to [handler] instead of
  /// the network: the test sees exactly what the SDK would send.
  void serve(Future<http.Response> Function(http.Request request) handler) {
    requests = [];
    client = SupabaseClient(
      'http://supabase.test',
      'sb_publishable_test',
      // No automatic retries: they only make the failure tests slow.
      postgrestOptions: const PostgrestClientOptions(retryEnabled: false),
      httpClient: MockClient((request) {
        requests.add(request);
        return handler(request);
      }),
    );
    addTearDown(client.dispose);
    repository = ChatRepository(client);
  }

  /// Answers every request with an error as PostgREST returns it.
  void serveError(String code, int status) => serve(
    (request) async =>
        _json(request, {'code': code, 'message': 'error $code'}, status),
  );

  group('fetchPage', () {
    test('asks for the latest messages, and one more', () async {
      serve((request) async => _json(request, _rows(from: 3, count: 3)));

      final page = await repository.fetchPage(_eventId);

      expect(requests.single.url.path, '/rest/v1/messages');
      expect(requests.single.url.queryParameters, {
        'select': _select,
        'event_id': 'eq.$_eventId',
        'order': 'id.desc.nullslast',
        'limit': '51',
      });
      expect(page.messages.map((m) => m.id), [3, 2, 1]);
      expect(page.hasOlder, isFalse);
    });

    test('asks for the messages before one', () async {
      serve((request) async => _json(request, <Object>[]));

      final page = await repository.fetchPage(_eventId, before: 40);

      expect(requests.single.url.queryParameters['id'], 'lt.40');
      expect(page.messages, isEmpty);
      expect(page.hasOlder, isFalse);
    });

    test('a full page without one more is the last one', () async {
      serve((request) async => _json(request, _rows(from: 50, count: 50)));

      final page = await repository.fetchPage(_eventId);

      expect(page.messages, hasLength(50));
      expect(page.hasOlder, isFalse);
    });

    test('the one more says that there are older ones, and is not in the '
        'page', () async {
      serve((request) async => _json(request, _rows(from: 80, count: 51)));

      final page = await repository.fetchPage(_eventId);

      expect(page.messages, hasLength(50));
      expect(page.messages.last.id, 31);
      expect(page.from, 31);
      expect(page.hasOlder, isTrue);
    });

    test('translates a failed connection into network', () {
      serve((_) async => throw http.ClientException('Connection refused'));

      expect(repository.fetchPage(_eventId), throwsA(ChatFailure.network));
    });

    test('translates a row the app cannot read into unknown', () {
      serve(
        (request) async => _json(request, [
          {..._row(1), 'body': null},
        ]),
      );

      expect(repository.fetchPage(_eventId), throwsA(ChatFailure.unknown));
    });
  });

  group('fetchFrom', () {
    test('asks for everything from an id, that one too', () async {
      serve((request) async => _json(request, _rows(from: 9, count: 1)));

      // Message 8 was deleted: the page still starts there.
      final page = await repository.fetchFrom(_eventId, 8);

      expect(requests.single.url.queryParameters, {
        'select': _select,
        'event_id': 'eq.$_eventId',
        'id': 'gte.8',
        'order': 'id.desc.nullslast',
        'limit': '1000',
      });
      expect(page.messages.map((m) => m.id), [9]);
      expect(page.from, 8);
    });

    test('without an id, asks for the whole chat', () async {
      serve((request) async => _json(request, _rows(from: 2, count: 2)));

      final page = await repository.fetchFrom(_eventId, null);

      expect(requests.single.url.queryParameters, isNot(contains('id')));
      expect(page.messages, hasLength(2));
      expect(page.hasOlder, isFalse);
    });

    test('a full answer starts at its oldest message', () async {
      serve((request) async => _json(request, _rows(from: 3000, count: 1000)));

      final page = await repository.fetchFrom(_eventId, 8);

      expect(page.from, 2001);
    });
  });

  group('send', () {
    test('sends the event and the clean text, and returns the row', () async {
      serve((request) async => _json(request, _row(7), 201));

      final message = await repository.send(_eventId, '  Llego tarde\n');

      expect(requests.single.method, 'POST');
      expect(requests.single.url.path, '/rest/v1/messages');
      expect(requests.single.url.queryParameters['select'], _select);
      expect(jsonDecode(requests.single.body), {
        'event_id': _eventId,
        'body': 'Llego tarde',
      });
      expect(message, Message.fromJson(_row(7)));
    });

    test('does not ask the server about a text that is not valid', () async {
      serve((request) async => _json(request, _row(7), 201));

      for (final text in [' \n', 'a' * 1001]) {
        await expectLater(
          repository.send(_eventId, text),
          throwsA(ChatFailure.invalidMessage),
        );
      }
      expect(requests, isEmpty);
    });

    for (final (code, status, failure) in [
      ('PT429', 429, ChatFailure.tooMany),
      ('42501', 403, ChatFailure.notMember),
      ('23514', 400, ChatFailure.invalidMessage),
      ('XX000', 500, ChatFailure.unknown),
    ]) {
      test('translates $code into ${failure.name}', () {
        serveError(code, status);

        expect(repository.send(_eventId, 'Hola'), throwsA(failure));
      });
    }

    test('translates a failed connection into network', () {
      serve((_) async => throw http.ClientException('Connection refused'));

      expect(repository.send(_eventId, 'Hola'), throwsA(ChatFailure.network));
    });
  });

  group('delete', () {
    test('deletes by id', () async {
      serve(
        (request) async => _json(request, [
          {'id': 7},
        ]),
      );

      await repository.delete(7);

      expect(requests.single.method, 'DELETE');
      expect(requests.single.url.path, '/rest/v1/messages');
      expect(requests.single.url.queryParameters, {
        'id': 'eq.7',
        'select': 'id',
      });
    });

    test('says so when nothing was deleted', () {
      serve((request) async => _json(request, <Object>[]));

      expect(repository.delete(7), throwsA(ChatFailure.notFound));
    });
  });
}
