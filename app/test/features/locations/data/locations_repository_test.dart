import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rumbo/features/locations/data/locations_repository.dart';
import 'package:rumbo/features/locations/domain/live_location.dart';
import 'package:rumbo/features/locations/domain/location_failure.dart';
import 'package:rumbo/features/locations/domain/on_the_way.dart';
import 'package:rumbo/features/locations/domain/travel_mode.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _url = 'http://supabase.test';
const _eventId = 'eeeeeeee-0000-0000-0000-000000000001';

const _row = <String, dynamic>{
  'id': 'location-1',
  'user_id': 'user-2',
  'lat': 40.4168,
  'lng': -3.7038,
  'accuracy_m': 12.5,
  'travel_mode': 'walking',
  'distance_m': 850,
  'eta_s': 600,
  'updated_at': '2027-01-15T19:00:00+00:00',
  'arrived_at': null,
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
  late List<http.Request> requests;
  late SupabaseClient client;
  late LocationsRepository repository;

  /// A real Supabase client whose HTTP requests go to [handler].
  void serve(Future<http.Response> Function(http.Request request) handler) {
    requests = [];
    client = SupabaseClient(
      _url,
      'sb_publishable_test',
      postgrestOptions: const PostgrestClientOptions(retryEnabled: false),
      httpClient: MockClient((request) {
        requests.add(request);
        return handler(request);
      }),
    );
    repository = LocationsRepository(client);
  }

  tearDown(() => client.dispose());

  group('fetchLocations', () {
    test('asks for the locations of the event', () async {
      serve((request) async => _json(request, [_row]));

      final locations = await repository.fetchLocations(_eventId);

      expect(requests.single.url.path, '/rest/v1/live_locations');
      expect(requests.single.url.queryParameters, {
        'select':
            'id,user_id,lat,lng,accuracy_m,travel_mode,distance_m,eta_s,'
            'updated_at,arrived_at',
        'event_id': 'eq.$_eventId',
      });
      expect(locations, [LiveLocation.fromJson(_row)]);
    });

    test('translates a failed connection into network', () {
      serve((_) async => throw http.ClientException('Connection refused'));

      expect(
        repository.fetchLocations(_eventId),
        throwsA(LocationFailure.network),
      );
    });

    test('translates a row the app cannot read into unknown', () {
      serve(
        (request) async => _json(request, [
          {..._row, 'travel_mode': 'flying'},
        ]),
      );

      expect(
        repository.fetchLocations(_eventId),
        throwsA(LocationFailure.unknown),
      );
    });
  });

  group('share', () {
    Future<RouteEstimate> share() => repository.share(
      eventId: _eventId,
      latitude: 40.4168,
      longitude: -3.7038,
      accuracyM: 12.5,
      travelMode: TravelMode.driving,
    );

    test('sends the position to the function and reads the route', () async {
      serve(
        (request) async => _json(request, {'distance_m': 850, 'eta_s': 600}),
      );

      final estimate = await share();

      final request = requests.single;
      expect(request.method, 'POST');
      expect(request.url.path, '/functions/v1/update-location');
      expect(jsonDecode(request.body), {
        'event_id': _eventId,
        'lat': 40.4168,
        'lng': -3.7038,
        'accuracy_m': 12.5,
        'travel_mode': 'driving',
      });
      expect(estimate, (distanceM: 850, eta: const Duration(minutes: 10)));
    });

    test('works without a route', () async {
      serve(
        (request) async => _json(request, {'distance_m': null, 'eta_s': null}),
      );

      expect(await share(), (distanceM: null, eta: null));
    });

    test('translates cannot_share into cannotShare', () {
      serve((request) async => _json(request, {'error': 'cannot_share'}, 403));

      expect(share(), throwsA(LocationFailure.cannotShare));
    });

    test('translates the other errors into unknown', () async {
      for (final (status, error) in [
        (400, 'invalid_body'),
        (401, 'unauthorized'),
        (403, 'blocked'),
        (500, 'internal'),
      ]) {
        serve((request) async => _json(request, {'error': error}, status));

        await expectLater(
          share(),
          throwsA(LocationFailure.unknown),
          reason: error,
        );
      }
    });

    test('translates an answer the app cannot read into unknown', () {
      serve((request) async => _json(request, {'distance_m': 'far'}));

      expect(share(), throwsA(LocationFailure.unknown));
    });

    test('translates a failed connection into network', () {
      serve((_) async => throw http.ClientException('Connection refused'));

      expect(share(), throwsA(LocationFailure.network));
    });
  });

  test('stopSharing deletes the position in that event', () async {
    serve((request) async => http.Response('', 204, request: request));

    await repository.stopSharing(_eventId);

    final request = requests.single;
    expect(request.method, 'DELETE');
    expect(request.url.path, '/rest/v1/live_locations');
    expect(request.url.queryParameters, {'event_id': 'eq.$_eventId'});
  });

  group('markArrived', () {
    test('calls mark_arrived', () async {
      serve((request) async => http.Response('', 204, request: request));

      await repository.markArrived(_eventId);

      expect(requests.single.url.path, '/rest/v1/rpc/mark_arrived');
      expect(jsonDecode(requests.single.body), {'eid': _eventId});
    });

    test('translates each error of the database', () async {
      for (final (code, status, failure) in [
        ('42501', 403, LocationFailure.cannotShare),
        // PostgREST answers 500 to the codes it does not know.
        ('P0002', 500, LocationFailure.notSharing),
        ('23514', 400, LocationFailure.tooFar),
        ('XX000', 500, LocationFailure.unknown),
      ]) {
        serve((request) async => _error(request, code, status));

        await expectLater(
          repository.markArrived(_eventId),
          throwsA(failure),
          reason: code,
        );
      }
    });
  });
}
