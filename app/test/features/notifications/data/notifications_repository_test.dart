import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rumbo/features/notifications/data/notifications_repository.dart';
import 'package:rumbo/features/notifications/domain/notifications_failure.dart';
import 'package:rumbo/features/notifications/domain/unseen_notification.dart';
import 'package:rumbo/features/polls/domain/poll_kind.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final _now = DateTime.utc(2027, 1, 15, 19);

/// The columns that only the alerts about an event fill in.
const _noChange = {
  'date_changed': false,
  'place_changed': false,
  'event_starts_at': null,
  'repeat_id': null,
};

http.Response _json(http.Request request, Object? body, [int status = 200]) =>
    http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
      request: request,
    );

void main() {
  late List<http.Request> requests;
  late NotificationsRepository repository;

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
    repository = NotificationsRepository(client, now: () => _now);
  }

  group('fetchUnseen', () {
    final rows = [
      {
        'id': 'n-1',
        ..._noChange,
        'event_id': 'event-1',
        'kind': 'member_joined',
        'actor_id': 'user-2',
        'created_at': '2027-01-15T18:00:00+00:00',
        'polls': null,
      },
      {
        'id': 'n-2',
        ..._noChange,
        'event_id': 'event-1',
        'kind': 'poll_closed',
        'actor_id': null,
        'created_at': '2027-01-15T18:30:00+00:00',
        'polls': {
          'kind': 'place',
          'closed_at': '2027-01-15T18:30:00+00:00',
          'winning_option_id': 'option-1',
        },
      },
      {
        'id': 'n-3',
        ..._noChange,
        'event_id': 'event-gone',
        'kind': 'poll_opened',
        'actor_id': null,
        'created_at': '2027-01-15T18:40:00+00:00',
        'polls': {'kind': 'date', 'closed_at': null, 'winning_option_id': null},
      },
    ];

    Future<http.Response> server(http.Request request) async =>
        switch (request.url.path) {
          '/rest/v1/notifications' => _json(request, rows),
          '/rest/v1/events' => _json(request, [
            {'id': 'event-1', 'title': 'Cena'},
          ]),
          '/rest/v1/profiles' => _json(request, [
            {'id': 'user-2', 'display_name': 'Luis'},
          ]),
          _ => _json(request, null, 404),
        };

    test('asks for the unseen ones since a moment, oldest first', () async {
      serve(server);
      await repository.fetchUnseen(since: DateTime.utc(2027, 1, 8, 19));

      final query = requests.first.url.queryParameters;
      expect(requests.first.url.path, '/rest/v1/notifications');
      expect(query['seen_at'], 'is.null');
      // The number of unread messages tells about the chat.
      expect(query['kind'], 'neq.chat_message');
      expect(query['created_at'], 'gte.2027-01-08T19:00:00.000Z');
      expect(query['order'], 'created_at.asc.nullslast');
      expect(
        query['select'],
        allOf(
          contains('polls(kind,closed_at,winning_option_id)'),
          contains('repeat_id'),
        ),
      );
      expect(
        requests.skip(1).map((r) => r.url.queryParameters['id']),
        unorderedEquals(['in.("event-1","event-gone")', 'in.("user-2")']),
      );
    });

    test(
      'a repetition brings the new event, and opens its invitation',
      () async {
        serve(
          (request) async => switch (request.url.path) {
            '/rest/v1/notifications' => _json(request, [
              {
                ...rows.first,
                'kind': 'event_repeated',
                'actor_id': null,
                'repeat_id': 'event-9',
              },
            ]),
            _ => server(request),
          },
        );
        final [repeated] = await repository.fetchUnseen(since: _now);

        expect(repeated.kind, NotificationKind.eventRepeated);
        // The title of the old event: the user cannot see the new one yet.
        expect(repeated.eventTitle, 'Cena');
        expect(repeated.repeatId, 'event-9');
        expect(repeated.route, '/join/event-9');
      },
    );

    test('joins the names, and skips events the user cannot see', () async {
      serve(server);
      final unseen = await repository.fetchUnseen(since: _now);

      expect(unseen.map((n) => n.id), ['n-1', 'n-2']);
      final [joined, closed] = unseen;
      expect(joined.kind, NotificationKind.memberJoined);
      expect(joined.eventTitle, 'Cena');
      expect(joined.actorName, 'Luis');
      expect(closed.kind, NotificationKind.pollClosed);
      expect(closed.pollKind, PollKind.place);
      expect(closed.pollClosed, isTrue);
      expect(closed.hasWinner, isTrue);
    });

    test('with none, asks nothing else', () async {
      serve((request) async => _json(request, []));

      expect(await repository.fetchUnseen(since: _now), isEmpty);
      expect(requests, hasLength(1));
    });

    test('a kind the app does not know does not hide the others', () async {
      serve(
        (request) async => request.url.path == '/rest/v1/notifications'
            ? _json(request, [
                {...rows.first, 'id': 'n-0', 'kind': 'added_later'},
                rows.first,
              ])
            : server(request),
      );

      final unseen = await repository.fetchUnseen(since: _now);
      expect(unseen.map((n) => n.id), ['n-1']);
    });

    test('reads what changed and the start of a reminder', () async {
      serve(
        (request) async => request.url.path == '/rest/v1/notifications'
            ? _json(request, [
                {
                  ...rows.first,
                  'kind': 'event_changed',
                  'actor_id': null,
                  'date_changed': true,
                },
                {
                  ...rows.first,
                  'kind': 'event_reminder',
                  'actor_id': null,
                  'event_starts_at': '2027-01-15T20:00:00+00:00',
                },
              ])
            : server(request),
      );

      final [changed, reminder] = await repository.fetchUnseen(since: _now);
      expect(
        requests.first.url.queryParameters['select'],
        contains('date_changed,place_changed,event_starts_at'),
      );
      expect(changed.kind, NotificationKind.eventChanged);
      expect((changed.dateChanged, changed.placeChanged), (true, false));
      expect(changed.eventStartsAt, isNull);
      expect(reminder.kind, NotificationKind.eventReminder);
      expect(reminder.eventStartsAt, DateTime.utc(2027, 1, 15, 20));
    });

    test('a row it cannot read is unknown', () async {
      serve(
        (request) async => request.url.path == '/rest/v1/notifications'
            ? _json(request, [
                {...rows.first, 'created_at': 'yesterday'},
              ])
            : server(request),
      );

      await expectLater(
        repository.fetchUnseen(since: _now),
        throwsA(NotificationsFailure.unknown),
      );
    });

    test('translates a failed connection into network', () async {
      serve((_) async => throw http.ClientException('Connection refused'));

      await expectLater(
        repository.fetchUnseen(since: _now),
        throwsA(NotificationsFailure.network),
      );
    });
  });

  group('marking', () {
    setUp(
      () => serve((request) async => http.Response('', 204, request: request)),
    );

    test('markSeen marks those ids with the time', () async {
      await repository.markSeen(['n-1', 'n-2']);

      expect(requests.single.method, 'PATCH');
      expect(requests.single.url.queryParameters, {'id': 'in.("n-1","n-2")'});
      expect(jsonDecode(requests.single.body), {
        'seen_at': '2027-01-15T19:00:00.000Z',
      });
    });

    test('markSeen with no ids sends nothing', () async {
      await repository.markSeen(const []);
      expect(requests, isEmpty);
    });

    test('markEventSeen marks the unseen ones of the event, but the chat and a '
        'repetition', () async {
      await repository.markEventSeen('event-1');

      expect(requests.single.method, 'PATCH');
      expect(requests.single.url.queryParameters, {
        'event_id': 'eq.event-1',
        'kind': 'not.in.("chat_message","event_repeated")',
        'seen_at': 'is.null',
      });
    });
  });
}
