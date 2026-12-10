import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rumbo/features/places/data/place_search_repository.dart';
import 'package:rumbo/features/places/domain/place_search_failure.dart';
import 'package:rumbo/features/places/domain/place_search_result.dart';

/// Two results in Nominatim's `jsonv2` format, trimmed to the fields used.
const _results = [
  {
    'name': 'Plaza Mayor',
    'display_name': 'Plaza Mayor, Sol, Centro, Madrid, 28012, España',
    'lat': '40.4155',
    'lon': '-3.7074',
  },
  {
    'name': 'Plaza Mayor',
    'display_name': 'Plaza Mayor, Salamanca, Castilla y León, España',
    'lat': '40.9650',
    'lon': '-5.6640',
  },
];

/// An answer with [json] as the body, encoded as UTF-8 without saying so.
http.Response _json(Object json, [int status = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(json)), status);

void main() {
  late List<http.Request> requests;
  late Future<http.Response> Function(http.Request) handler;
  late DateTime clock;
  late List<Duration> waits;

  PlaceSearchRepository repository({bool sendUserAgent = true}) =>
      PlaceSearchRepository(
        MockClient((request) {
          requests.add(request);
          return handler(request);
        }),
        sendUserAgent: sendUserAgent,
        now: () => clock,
        // Records the wait and returns at once. The clock only moves when a
        // test moves it, so searches started together all see the same time.
        wait: (duration) async => waits.add(duration),
      );

  setUp(() {
    requests = [];
    handler = (_) async => _json(_results);
    clock = DateTime.utc(2026, 12, 10, 12);
    waits = [];
  });

  group('search', () {
    test('asks Nominatim for a few results in Spanish', () async {
      await repository().search('  plaza mayor ');

      final uri = requests.single.url;
      expect(uri.scheme, 'https');
      expect(uri.host, 'nominatim.openstreetmap.org');
      expect(uri.path, '/search');
      expect(uri.queryParameters, {
        'q': 'plaza mayor',
        'format': 'jsonv2',
        'limit': '5',
        'accept-language': 'es',
      });
    });

    test('identifies the app on Android and iOS', () async {
      await repository().search('plaza mayor');

      expect(
        requests.single.headers['User-Agent'],
        'Rumbo (+https://github.com/maarino02/rumbo)',
      );
    });

    test('sets no User-Agent on the web', () async {
      await repository(sendUserAgent: false).search('plaza mayor');

      expect(requests.single.headers, isNot(contains('User-Agent')));
    });

    test('returns the results in order, with accents', () async {
      final results = await repository().search('plaza mayor');

      expect(results, const [
        PlaceSearchResult(
          name: 'Plaza Mayor',
          address: 'Plaza Mayor, Sol, Centro, Madrid, 28012, España',
          latitude: 40.4155,
          longitude: -3.7074,
        ),
        PlaceSearchResult(
          name: 'Plaza Mayor',
          address: 'Plaza Mayor, Salamanca, Castilla y León, España',
          latitude: 40.965,
          longitude: -5.664,
        ),
      ]);
    });

    test('nothing found is an empty list', () async {
      handler = (_) async => _json(const []);

      expect(await repository().search('xyzzy'), isEmpty);
    });

    test('a query shorter than 3 characters sends nothing', () async {
      expect(await repository().search(' ab '), isEmpty);
      expect(requests, isEmpty);
    });
  });

  group('one request per second', () {
    test('the first request does not wait', () async {
      await repository().search('plaza mayor');

      expect(waits, isEmpty);
    });

    test(
      'a request right after another waits for the rest of the second',
      () async {
        final search = repository();
        await search.search('plaza mayor');
        clock = clock.add(const Duration(milliseconds: 300));

        await search.search('puerta del sol');

        expect(waits, [const Duration(milliseconds: 700)]);
        expect(requests, hasLength(2));
      },
    );

    test('a request a second later does not wait', () async {
      final search = repository();
      await search.search('plaza mayor');
      clock = clock.add(const Duration(seconds: 1));

      await search.search('puerta del sol');

      expect(waits, isEmpty);
    });

    test('searches started together go one second apart', () async {
      final search = repository();

      // None is awaited before the others start. The third starts while the
      // second is still waiting for its turn: it must wait behind it, not
      // alongside it.
      await Future.wait([
        search.search('plaza mayor'),
        search.search('puerta del sol'),
        search.search('gran vía'),
      ]);

      expect(waits, [const Duration(seconds: 1), const Duration(seconds: 2)]);
      expect(requests, hasLength(3));
    });

    test('a query too short to send does not use a turn', () async {
      final search = repository();
      await search.search('ab');

      await search.search('plaza mayor');

      expect(waits, isEmpty);
    });
  });

  group('failures', () {
    Future<void> expectFailure(PlaceSearchFailure failure) =>
        expectLater(repository().search('plaza mayor'), throwsA(failure));

    test('no connection', () async {
      handler = (_) => throw http.ClientException('Failed host lookup');
      await expectFailure(PlaceSearchFailure.network);
    });

    test('429 Too Many Requests', () async {
      handler = (_) async => http.Response('', 429);
      await expectFailure(PlaceSearchFailure.rateLimited);
    });

    test('403 Forbidden, when Nominatim blocks a client', () async {
      handler = (_) async => http.Response('', 403);
      await expectFailure(PlaceSearchFailure.rateLimited);
    });

    test('a server error', () async {
      handler = (_) async => http.Response('', 500);
      await expectFailure(PlaceSearchFailure.unknown);
    });

    test('a body that is not JSON', () async {
      handler = (_) async => http.Response('<html>', 200);
      await expectFailure(PlaceSearchFailure.unknown);
    });

    test('JSON of another shape', () async {
      handler = (_) async => _json({'error': 'Bad request'});
      await expectFailure(PlaceSearchFailure.unknown);
    });

    test('coordinates that are not numbers', () async {
      handler = (_) async => _json([
        {'name': 'X', 'display_name': 'X', 'lat': 'north', 'lon': '0'},
      ]);
      await expectFailure(PlaceSearchFailure.unknown);
    });
  });
}
