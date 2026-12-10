import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:rumbo/features/places/domain/place_search_failure.dart';
import 'package:rumbo/features/places/domain/place_search_result.dart';

/// The search repository of the whole app.
///
/// Not autoDispose: the time of the last request must outlive the screens,
/// or closing and reopening the search would skip the wait between requests.
final placeSearchRepositoryProvider = Provider<PlaceSearchRepository>((ref) {
  final client = http.Client();
  ref.onDispose(client.close);
  return PlaceSearchRepository(client);
});

/// Finds places by name or address with Nominatim, OpenStreetMap's search.
///
/// Follows Nominatim's usage policy: at most one request per second, an
/// identifying User-Agent, and searches only when the user asks (the screen
/// must not search on every key).
class PlaceSearchRepository {
  PlaceSearchRepository(
    this._client, {
    bool? sendUserAgent,
    DateTime Function()? now,
    Future<void> Function(Duration)? wait,
  }) : _sendUserAgent = sendUserAgent ?? !kIsWeb,
       _now = now ?? DateTime.now,
       _wait = wait ?? Future<void>.delayed;

  final http.Client _client;

  /// Browsers do not let a page set the User-Agent: on the web, Nominatim
  /// identifies the app by the Referer that the browser sends instead.
  final bool _sendUserAgent;

  // The clock and the wait, so that tests can control the time.
  final DateTime Function() _now;
  final Future<void> Function(Duration) _wait;

  /// The fewest characters worth searching for.
  static const minQueryLength = 3;

  static const maxResults = 5;

  static const _minInterval = Duration(seconds: 1);
  static const _timeout = Duration(seconds: 10);
  static const _userAgent = 'Rumbo (+https://github.com/maarino02/rumbo)';

  /// When the last request was sent, or is due to be sent.
  DateTime? _lastRequest;

  /// The places that match [query], best first; empty if none does, or if
  /// [query] is shorter than [minQueryLength] (then nothing is sent).
  ///
  /// Throws a [PlaceSearchFailure].
  Future<List<PlaceSearchResult>> search(String query) async {
    final text = query.trim();
    if (text.runes.length < minQueryLength) return const [];

    await _waitForTurn();

    final uri = Uri.https('nominatim.openstreetmap.org', '/search', {
      'q': text,
      'format': 'jsonv2',
      'limit': '$maxResults',
      'accept-language': 'es',
    });
    final http.Response response;
    try {
      response = await _client
          .get(uri, headers: {if (_sendUserAgent) 'User-Agent': _userAgent})
          .timeout(_timeout);
    } on http.ClientException {
      throw PlaceSearchFailure.network;
    } on TimeoutException {
      throw PlaceSearchFailure.network;
    }

    switch (response.statusCode) {
      case 200:
        break;
      case 403 || 429:
        throw PlaceSearchFailure.rateLimited;
      default:
        throw PlaceSearchFailure.unknown;
    }

    try {
      // bodyBytes and utf8, not body: without a charset in the response,
      // `body` would read the accents as Latin-1.
      final results = jsonDecode(utf8.decode(response.bodyBytes)) as List;
      return [
        for (final result in results)
          PlaceSearchResult.fromNominatim(result as Map<String, dynamic>),
      ];
    } on FormatException {
      throw PlaceSearchFailure.unknown;
    } on TypeError {
      // A field of an unexpected type, such as a number instead of a list.
      throw PlaceSearchFailure.unknown;
    }
  }

  /// Waits until at least [_minInterval] after the previous request.
  ///
  /// The turn is reserved before the first await: a second search started
  /// meanwhile sees it and waits behind it, instead of both going at once.
  Future<void> _waitForTurn() async {
    final now = _now();
    final last = _lastRequest;
    final earliest = last?.add(_minInterval);
    final turn = earliest != null && earliest.isAfter(now) ? earliest : now;
    _lastRequest = turn;
    if (turn.isAfter(now)) await _wait(turn.difference(now));
  }
}
