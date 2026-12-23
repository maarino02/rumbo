import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rumbo/features/events/data/events_repository.dart';
import 'package:rumbo/features/events/domain/event_edit.dart';
import 'package:rumbo/features/events/domain/event_failure.dart';
import 'package:rumbo/features/events/domain/member_role.dart';
import 'package:rumbo/features/events/domain/rsvp.dart';
import 'package:rumbo/features/places/domain/place.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _url = 'http://supabase.test';
const _eventId = 'eeeeeeee-0000-0000-0000-000000000001';
const _eventSelect =
    'id,organizer_id,title,description,starts_at,ends_at,'
    'open_ended,place_name,place_lat,place_lng,invite_code,'
    'cancelled_at';
const _eventRow = {
  'id': _eventId,
  'organizer_id': 'user-1',
  'title': 'Cena',
  'description': null,
  'starts_at': '2027-01-15T19:00:00+00:00',
  'ends_at': '2027-01-15T21:00:00+00:00',
  'open_ended': false,
  'place_name': null,
  'place_lat': null,
  'place_lng': null,
  'invite_code': 'abcdefghijklmnop',
};
const _memberRow = {
  'id': 'member-1',
  'role': 'organizer',
  'rsvp': 'going',
  'joined_at': '2026-12-02T10:00:00+00:00',
  'profile': {
    'id': 'user-1',
    'display_name': 'Ana',
    'avatar_path': null,
    'updated_at': '2026-12-01T09:00:00+00:00',
  },
};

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
  late EventsRepository repository;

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
    repository = EventsRepository(client);
  }

  tearDown(() => client.dispose());

  group('fetchMyEvents', () {
    test('asks for the listed columns, by date, undated last', () async {
      serve((request) async => _json(request, [_eventRow]));

      final events = await repository.fetchMyEvents();

      expect(events.single.title, 'Cena');
      final request = requests.single;
      expect(request.method, 'GET');
      expect(request.url.path, '/rest/v1/events');
      // No filter by user: Row-Level Security returns only the user's events.
      expect(request.url.queryParameters, {
        'select': _eventSelect,
        'order': 'starts_at.asc.nullslast',
      });
    });

    test('translates a failed connection into network', () {
      serve((_) async => throw http.ClientException('Connection refused'));

      expect(repository.fetchMyEvents(), throwsA(EventFailure.network));
    });
  });

  group('fetchEvent', () {
    test('asks for one event by id', () async {
      serve((request) async => _json(request, _eventRow));

      final event = await repository.fetchEvent(_eventId);

      expect(event.id, _eventId);
      expect(requests.single.url.queryParameters, {
        'select': _eventSelect,
        'id': 'eq.$_eventId',
      });
    });

    test('translates "no row" into notFound', () {
      // What PostgREST answers to .single() when RLS hides the row.
      serve(
        (request) async => _json(request, {
          'code': 'PGRST116',
          'message': 'Cannot coerce the result to a single JSON object',
        }, 406),
      );

      expect(repository.fetchEvent(_eventId), throwsA(EventFailure.notFound));
    });
  });

  group('fetchMembers', () {
    test('embeds the profile of each member', () async {
      serve((request) async => _json(request, [_memberRow]));

      final members = await repository.fetchMembers(_eventId);

      expect(members.single.role, MemberRole.organizer);
      expect(members.single.profile.displayName, 'Ana');
      final request = requests.single;
      expect(request.url.path, '/rest/v1/event_members');
      expect(request.url.queryParameters, {
        'select':
            'id,role,rsvp,joined_at,'
            'profile:profiles(id,display_name,avatar_path,updated_at)',
        'event_id': 'eq.$_eventId',
        'order': 'joined_at.asc.nullslast',
      });
    });

    test('changes the answer of a member by the id of its row', () async {
      serve(
        (request) async => _json(request, {..._memberRow, 'rsvp': 'not_going'}),
      );

      final member = await repository.setRsvp('member-1', Rsvp.notGoing);

      expect(member.rsvp, Rsvp.notGoing);
      final request = requests.single;
      expect(request.method, 'PATCH');
      expect(request.url.path, '/rest/v1/event_members');
      expect(request.url.queryParameters['id'], 'eq.member-1');
      expect(jsonDecode(request.body), {'rsvp': 'not_going'});
    });

    test('translates a row the app cannot read into unknown', () {
      serve(
        (request) async => _json(request, [
          {..._memberRow, 'role': 'admin'},
        ]),
      );

      expect(repository.fetchMembers(_eventId), throwsA(EventFailure.unknown));
    });
  });

  group('create', () {
    test('sends only the columns the user may write', () async {
      serve((request) async => _json(request, _eventRow));

      await repository.create(
        title: '  Cena  ',
        description: '   ',
        // A local time: it must be sent in UTC.
        dates: (
          startsAt: DateTime.utc(2027, 1, 15, 19).toLocal(),
          endsAt: DateTime.utc(2027, 1, 15, 21).toLocal(),
          openEnded: false,
        ),
        place: const Place(name: ' Sol ', latitude: 40, longitude: -3),
      );

      final request = requests.single;
      expect(request.method, 'POST');
      expect(request.url.path, '/rest/v1/events');
      expect(request.url.queryParameters['select'], _eventSelect);
      expect(jsonDecode(request.body), {
        'title': 'Cena',
        'description': null,
        'starts_at': '2027-01-15T19:00:00.000Z',
        'ends_at': '2027-01-15T21:00:00.000Z',
        'open_ended': false,
        'place_name': 'Sol',
        'place_lat': 40.0,
        'place_lng': -3.0,
      });
    });

    test('a repetition also sends the event it repeats', () async {
      serve((request) async => _json(request, _eventRow));

      await repository.create(title: 'Cena', repeatedFrom: 'event-0');

      expect(jsonDecode(requests.single.body), {
        'title': 'Cena',
        'description': null,
        'starts_at': null,
        'ends_at': null,
        'open_ended': false,
        'place_name': null,
        'place_lat': null,
        'place_lng': null,
        'repeated_from': 'event-0',
      });
    });

    test('translates a check violation into invalidData', () {
      serve(
        (request) async => _json(request, {
          'code': '23514',
          'message': 'violates check constraint "events_ends_after_start"',
        }, 400),
      );

      expect(
        repository.create(title: 'Cena'),
        throwsA(EventFailure.invalidData),
      );
    });
  });

  group('update', () {
    test('sends only the columns that changed', () async {
      serve((request) async => _json(request, _eventRow));

      await repository.update(
        _eventId,
        const EventEdit(title: ' Cena ', description: 'Trae postre'),
      );

      final request = requests.single;
      expect(request.method, 'PATCH');
      expect(request.url.queryParameters['id'], 'eq.$_eventId');
      expect(request.url.queryParameters['select'], _eventSelect);
      // Not the dates nor the place: a poll may have set them meanwhile.
      expect(jsonDecode(request.body), {
        'title': 'Cena',
        'description': 'Trae postre',
      });
    });

    test('dates and place go in pairs, also to clear them', () async {
      serve((request) async => _json(request, _eventRow));

      await repository.update(
        _eventId,
        const EventEdit(
          description: '  ',
          dates: noDates,
          place: (value: null),
        ),
      );

      expect(jsonDecode(requests.single.body), {
        'description': null,
        'starts_at': null,
        'ends_at': null,
        'open_ended': false,
        'place_name': null,
        'place_lat': null,
        'place_lng': null,
      });
    });

    test('sends new dates and place in UTC and with coordinates', () async {
      serve((request) async => _json(request, _eventRow));

      await repository.update(
        _eventId,
        EventEdit(
          dates: (
            startsAt: DateTime.utc(2027, 1, 15, 19),
            endsAt: DateTime.utc(2027, 1, 15, 21),
            openEnded: true,
          ),
          place: (value: const Place(name: 'Sol', latitude: 40, longitude: -3)),
        ),
      );

      expect(jsonDecode(requests.single.body), {
        'starts_at': '2027-01-15T19:00:00.000Z',
        'ends_at': '2027-01-15T21:00:00.000Z',
        'open_ended': true,
        'place_name': 'Sol',
        'place_lat': 40.0,
        'place_lng': -3.0,
      });
    });
  });

  group('previewInvite', () {
    test('calls the database function and reads the row', () async {
      serve(
        (request) async => _json(request, [
          {
            'title': 'Cena',
            'starts_at': '2027-01-15T19:00:00+00:00',
            'ends_at': '2027-01-15T21:00:00+00:00',
            'open_ended': false,
            'place_name': 'Casa de Ana',
            'organizer_name': 'Ana',
            'is_member': false,
          },
        ]),
      );

      final preview = await repository.previewInvite('abc');

      final request = requests.single;
      expect(request.method, 'POST');
      expect(request.url.path, '/rest/v1/rpc/event_preview');
      expect(jsonDecode(request.body), {'code': 'abc'});
      expect(preview!.title, 'Cena');
      expect(preview.organizerName, 'Ana');
      expect(preview.isMember, isFalse);
      expect(preview.startsAt, DateTime.utc(2027, 1, 15, 19));
      expect(preview.placeName, 'Casa de Ana');
    });

    test('a code that leads nowhere is null', () async {
      serve((request) async => _json(request, <Object>[]));

      expect(await repository.previewInvite('abc'), isNull);
    });
  });

  group('joinEvent', () {
    test('calls the database function and returns the event id', () async {
      serve((request) async => _json(request, _eventId));

      expect(await repository.joinEvent('abc'), _eventId);
      expect(requests.single.url.path, '/rest/v1/rpc/join_event');
      expect(jsonDecode(requests.single.body), {'code': 'abc'});
    });

    test('translates P0002 into invalidInvite', () {
      serve(
        (request) async => _json(request, {
          'code': 'P0002',
          'message': 'Invalid invite code',
        }, 400),
      );

      expect(repository.joinEvent('abc'), throwsA(EventFailure.invalidInvite));
    });
  });

  group('regenerateInviteCode', () {
    test('calls the database function and returns the new code', () async {
      serve((request) async => _json(request, 'NEWCODE-1234567'));

      final code = await repository.regenerateInviteCode(_eventId);

      expect(code, 'NEWCODE-1234567');
      final request = requests.single;
      expect(request.method, 'POST');
      expect(request.url.path, '/rest/v1/rpc/regenerate_invite_code');
      expect(jsonDecode(request.body), {'eid': _eventId});
    });

    test('translates P0002 (not the organizer) into notFound', () {
      serve(
        (request) async => _json(request, {
          'code': 'P0002',
          'message': 'Event not found',
        }, 400),
      );

      expect(
        repository.regenerateInviteCode(_eventId),
        throwsA(EventFailure.notFound),
      );
    });
  });

  group('repeatInviteCode', () {
    test('calls the database function and returns the code', () async {
      serve((request) async => _json(request, 'REPEAT-1234567'));

      final code = await repository.repeatInviteCode(_eventId);

      expect(code, 'REPEAT-1234567');
      final request = requests.single;
      expect(request.method, 'POST');
      expect(request.url.path, '/rest/v1/rpc/event_repeat_code');
      expect(jsonDecode(request.body), {'eid': _eventId});
    });

    test('a cancelled repetition, or one of others, is null', () async {
      serve(
        (request) async => http.Response(
          'null',
          200,
          headers: {'content-type': 'application/json'},
          request: request,
        ),
      );

      expect(await repository.repeatInviteCode(_eventId), isNull);
    });
  });

  group('cancelEvent', () {
    test('calls the database function', () async {
      serve((request) async => http.Response('', 204, request: request));

      await repository.cancelEvent(_eventId);

      final request = requests.single;
      expect(request.method, 'POST');
      expect(request.url.path, '/rest/v1/rpc/cancel_event');
      expect(jsonDecode(request.body), {'eid': _eventId});
    });

    test('translates P0002 (not the organizer) into notFound', () {
      serve(
        (request) async => _json(request, {
          'code': 'P0002',
          'message': 'Event not found',
        }, 400),
      );

      expect(repository.cancelEvent(_eventId), throwsA(EventFailure.notFound));
    });
  });

  group('deleteEvent and removeMember', () {
    test('delete by id and ask for the deleted ids', () async {
      serve(
        (request) async => _json(request, [
          {'id': 'x'},
        ]),
      );

      await repository.deleteEvent(_eventId);
      await repository.removeMember('member-2');

      expect(requests[0].method, 'DELETE');
      expect(requests[0].url.path, '/rest/v1/events');
      expect(requests[0].url.queryParameters, {
        'id': 'eq.$_eventId',
        'select': 'id',
      });
      expect(requests[1].method, 'DELETE');
      expect(requests[1].url.path, '/rest/v1/event_members');
      expect(requests[1].url.queryParameters['id'], 'eq.member-2');
    });

    test('deleting nothing is notFound, not a success', () {
      // What PostgREST answers when Row-Level Security hides the row.
      serve((request) async => _json(request, <Object>[]));

      expect(repository.deleteEvent(_eventId), throwsA(EventFailure.notFound));
      expect(
        repository.removeMember('member-2'),
        throwsA(EventFailure.notFound),
      );
    });
  });
}
