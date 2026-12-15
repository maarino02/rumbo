import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rumbo/features/places/domain/place.dart';
import 'package:rumbo/features/polls/data/polls_repository.dart';
import 'package:rumbo/features/polls/domain/poll.dart';
import 'package:rumbo/features/polls/domain/poll_choice.dart';
import 'package:rumbo/features/polls/domain/poll_failure.dart';
import 'package:rumbo/features/polls/domain/poll_kind.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _url = 'http://supabase.test';
const _eventId = 'eeeeeeee-0000-0000-0000-000000000001';

/// The SDK removes the spaces of the select string.
const _pollSelect =
    'id,event_id,kind,closes_at,closed_at,winning_option_id,'
    'poll_options!poll_options_poll_id_kind_fkey(id,position,starts_at,ends_at,'
    'open_ended,place_name,place_lat,place_lng,poll_votes(id,user_id))';

const _pollRow = {
  'id': 'poll-1',
  'event_id': _eventId,
  'kind': 'place',
  'closes_at': '2027-01-10T19:00:00+00:00',
  'closed_at': null,
  'winning_option_id': null,
  'poll_options': [
    {
      'id': 'option-1',
      'position': 1,
      'starts_at': null,
      'ends_at': null,
      'open_ended': false,
      'place_name': 'Casa de Ana',
      'place_lat': null,
      'place_lng': null,
      'poll_votes': [
        {'id': 'vote-1', 'user_id': 'user-2'},
      ],
    },
  ],
};

/// A JSON response to [request]. The SDK reads the request back from the
/// response, as a real HTTP client provides it.
http.Response _json(http.Request request, Object? body, [int status = 200]) =>
    http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
      request: request,
    );

/// An error as PostgREST returns it.
http.Response _error(http.Request request, String code, [int status = 400]) =>
    _json(request, {'code': code, 'message': 'error $code'}, status);

void main() {
  // Every request the repository makes, in order.
  late List<http.Request> requests;
  late SupabaseClient client;
  late PollsRepository repository;

  /// A real Supabase client whose HTTP requests go to [handler] instead of
  /// the network: the test sees exactly what the SDK would send.
  void serve(Future<http.Response> Function(http.Request request) handler) {
    requests = [];
    client = SupabaseClient(
      _url,
      'sb_publishable_test',
      // No automatic retries: they only make the failure tests slow.
      postgrestOptions: const PostgrestClientOptions(retryEnabled: false),
      httpClient: MockClient((request) {
        requests.add(request);
        return handler(request);
      }),
    );
    repository = PollsRepository(client);
  }

  tearDown(() => client.dispose());

  group('fetchPolls', () {
    test('asks for the polls of an event with options and votes', () async {
      serve((request) async => _json(request, [_pollRow]));

      final polls = await repository.fetchPolls(_eventId);

      expect(requests.single.url.path, '/rest/v1/polls');
      expect(requests.single.url.queryParameters, {
        'select': _pollSelect,
        'event_id': 'eq.$_eventId',
        'order': 'created_at.asc.nullslast',
      });
      expect(polls.single.options.single.votes.single.userId, 'user-2');
    });

    test('translates a failed connection into network', () {
      serve((_) async => throw http.ClientException('Connection refused'));

      expect(repository.fetchPolls(_eventId), throwsA(PollFailure.network));
    });

    test('translates a row the app cannot read into unknown', () {
      serve(
        (request) async => _json(request, [
          {..._pollRow, 'kind': 'time'},
        ]),
      );

      expect(repository.fetchPolls(_eventId), throwsA(PollFailure.unknown));
    });
  });

  group('createPoll', () {
    test('calls create_poll with the options in order, dates in UTC', () async {
      serve((request) async => _json(request, 'poll-1'));

      final id = await repository.createPoll(
        eventId: _eventId,
        kind: PollKind.date,
        closesAt: DateTime.utc(2027, 1, 10, 19).toLocal(),
        choices: [
          DateChoice(
            startsAt: DateTime.utc(2027, 1, 16, 19).toLocal(),
            endsAt: DateTime.utc(2027, 1, 16, 21).toLocal(),
          ),
          DateChoice(
            startsAt: DateTime.utc(2027, 1, 15, 19),
            endsAt: DateTime.utc(2027, 1, 15, 21),
          ),
        ],
      );

      expect(id, 'poll-1');
      final request = requests.single;
      expect(request.method, 'POST');
      expect(request.url.path, '/rest/v1/rpc/create_poll');
      expect(jsonDecode(request.body), {
        'eid': _eventId,
        'kind': 'date',
        'closes_at': '2027-01-10T19:00:00.000Z',
        'options': [
          {
            'starts_at': '2027-01-16T19:00:00.000Z',
            'ends_at': '2027-01-16T21:00:00.000Z',
            'open_ended': false,
          },
          {
            'starts_at': '2027-01-15T19:00:00.000Z',
            'ends_at': '2027-01-15T21:00:00.000Z',
            'open_ended': false,
          },
        ],
      });
    });

    test('sends place options as their three columns', () async {
      serve((request) async => _json(request, 'poll-2'));

      await repository.createPoll(
        eventId: _eventId,
        kind: PollKind.place,
        closesAt: DateTime.utc(2027, 1, 10, 19),
        choices: const [
          PlaceChoice(
            Place(name: 'Plaza Mayor', latitude: 40.4155, longitude: -3.7074),
          ),
          PlaceChoice(Place(name: 'Casa de Ana')),
        ],
      );

      expect((jsonDecode(requests.single.body) as Map)['options'], [
        {
          'place_name': 'Plaza Mayor',
          'place_lat': 40.4155,
          'place_lng': -3.7074,
        },
        {'place_name': 'Casa de Ana', 'place_lat': null, 'place_lng': null},
      ]);
    });

    test('a poll the policies reject is invalidData', () {
      serve((request) async => _error(request, '42501', 403));

      expect(
        repository.createPoll(
          eventId: _eventId,
          kind: PollKind.place,
          closesAt: DateTime.utc(2027, 1, 10, 19),
          choices: const [
            PlaceChoice(Place(name: 'A')),
            PlaceChoice(Place(name: 'B')),
          ],
        ),
        throwsA(PollFailure.invalidData),
      );
    });

    test('a wrong number of options is invalidData', () {
      serve((request) async => _error(request, '22023'));

      expect(
        repository.createPoll(
          eventId: _eventId,
          kind: PollKind.place,
          closesAt: DateTime.utc(2027, 1, 10, 19),
          choices: const [PlaceChoice(Place(name: 'A'))],
        ),
        throwsA(PollFailure.invalidData),
      );
    });
  });

  group('vote', () {
    test('sends only the option and reads the saved vote', () async {
      serve(
        (request) async =>
            _json(request, {'id': 'vote-9', 'user_id': 'user-1'}),
      );

      final vote = await repository.vote('option-1');

      expect(vote, const PollVote(id: 'vote-9', userId: 'user-1'));
      final request = requests.single;
      expect(request.method, 'POST');
      expect(request.url.path, '/rest/v1/poll_votes');
      expect(request.url.queryParameters['select'], 'id,user_id');
      expect(jsonDecode(request.body), {'option_id': 'option-1'});
    });

    test('a vote the policy rejects means the poll is closed', () {
      serve((request) async => _error(request, '42501', 403));

      expect(repository.vote('option-1'), throwsA(PollFailure.closed));
    });
  });

  group('unvote', () {
    test('deletes the vote by id and asks for the deleted id', () async {
      serve(
        (request) async => _json(request, [
          {'id': 'vote-1'},
        ]),
      );

      await repository.unvote('vote-1');

      final request = requests.single;
      expect(request.method, 'DELETE');
      expect(request.url.path, '/rest/v1/poll_votes');
      expect(request.url.queryParameters, {'id': 'eq.vote-1', 'select': 'id'});
    });

    test('deleting nothing means the poll is closed', () {
      // What PostgREST answers when Row-Level Security hides the row.
      serve((request) async => _json(request, <Object>[]));

      expect(repository.unvote('vote-1'), throwsA(PollFailure.closed));
    });
  });

  group('closeNow', () {
    test('calls close_poll_now with the poll id', () async {
      // A function that returns void answers 204 with no body.
      serve((request) async => http.Response('', 204, request: request));

      await repository.closeNow('poll-1');

      final request = requests.single;
      expect(request.url.path, '/rest/v1/rpc/close_poll_now');
      expect(jsonDecode(request.body), {'pid': 'poll-1'});
    });

    test('translates P0002 (not the organizer) into notFound', () {
      serve((request) async => _error(request, 'P0002'));

      expect(repository.closeNow('poll-1'), throwsA(PollFailure.notFound));
    });
  });

  group('deletePoll', () {
    test('deletes the poll by id and asks for the deleted id', () async {
      serve(
        (request) async => _json(request, [
          {'id': 'poll-1'},
        ]),
      );

      await repository.deletePoll('poll-1');

      final request = requests.single;
      expect(request.method, 'DELETE');
      expect(request.url.path, '/rest/v1/polls');
      expect(request.url.queryParameters, {'id': 'eq.poll-1', 'select': 'id'});
    });

    test('deleting nothing is notFound, not a success', () {
      serve((request) async => _json(request, <Object>[]));

      expect(repository.deletePoll('poll-1'), throwsA(PollFailure.notFound));
    });
  });
}
