import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rumbo/core/data/supabase_client_provider.dart';
import 'package:rumbo/features/events/domain/event.dart';
import 'package:rumbo/features/events/domain/event_failure.dart';
import 'package:rumbo/features/events/domain/event_member.dart';
import 'package:rumbo/features/events/domain/place.dart';
import 'package:rumbo/features/events/domain/rsvp.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final eventsRepositoryProvider = Provider<EventsRepository>(
  (ref) => EventsRepository(ref.watch(supabaseClientProvider)),
);

/// Reads and changes events and their members.
///
/// Row-Level Security decides what each user sees: the queries never filter
/// by user, the database returns only the events the user belongs to.
class EventsRepository {
  EventsRepository(this._client);

  final SupabaseClient _client;

  static const _eventColumns =
      'id, organizer_id, title, description, starts_at, ends_at, '
      'place_name, place_lat, place_lng, invite_code';

  /// `profile:profiles(...)` embeds the profile of each member, following the
  /// foreign key user_id -> profiles, under the key `profile`.
  static const _memberColumns =
      'id, role, rsvp, joined_at, '
      'profile:profiles(id, display_name, avatar_path, updated_at)';

  /// The events of the user, by start date. Events without a date (still
  /// being voted) go last.
  Future<List<Event>> fetchMyEvents() => _guard(() async {
    final rows = await _client
        .from('events')
        .select(_eventColumns)
        .order('starts_at', ascending: true, nullsFirst: false);
    return rows.map(Event.fromJson).toList();
  });

  /// One event. Throws [EventFailure.notFound] if it does not exist or the
  /// user is not a member.
  Future<Event> fetchEvent(String id) => _guard(() async {
    final row = await _client
        .from('events')
        .select(_eventColumns)
        .eq('id', id)
        .single();
    return Event.fromJson(row);
  });

  /// The members of an event, in the order they joined.
  Future<List<EventMember>> fetchMembers(String eventId) => _guard(() async {
    final rows = await _client
        .from('event_members')
        .select(_memberColumns)
        .eq('event_id', eventId)
        // The SDK orders descending unless told otherwise.
        .order('joined_at', ascending: true);
    return rows.map(EventMember.fromJson).toList();
  });

  /// Creates an event organized by the user and returns it.
  ///
  /// Only the columns the user may write are sent: the organizer and the
  /// invitation code come from the database.
  Future<Event> create({
    required String title,
    String? description,
    DateTime? startsAt,
    DateTime? endsAt,
    Place? place,
  }) => _guard(() async {
    final row = await _client
        .from('events')
        .insert({
          'title': title.trim(),
          'description': _nullIfBlank(description),
          'starts_at': startsAt?.toUtc().toIso8601String(),
          'ends_at': endsAt?.toUtc().toIso8601String(),
          'place_name': _nullIfBlank(place?.name),
          'place_lat': place?.latitude,
          'place_lng': place?.longitude,
        })
        .select(_eventColumns)
        .single();
    return Event.fromJson(row);
  });

  /// Changes the answer of a member and returns the member as saved.
  ///
  /// Only the user's own row can be changed, and only its `rsvp` column:
  /// Row-Level Security and the column privilege enforce it.
  Future<EventMember> setRsvp(String memberId, Rsvp rsvp) => _guard(() async {
    final row = await _client
        .from('event_members')
        .update({'rsvp': rsvp.dbValue})
        .eq('id', memberId)
        .select(_memberColumns)
        .single();
    return EventMember.fromJson(row);
  });

  /// The database stores "no text" as NULL, never as an empty string.
  static String? _nullIfBlank(String? value) {
    final trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  Future<T> _guard<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on PostgrestException catch (error, stackTrace) {
      Error.throwWithStackTrace(_toFailure(error), stackTrace);
    } on FormatException catch (_, stackTrace) {
      // A row the app cannot read (for example, an unknown role): not a
      // network problem, although FormatException is also an Exception.
      Error.throwWithStackTrace(EventFailure.unknown, stackTrace);
    } on Exception catch (_, stackTrace) {
      // Anything else comes from the HTTP request itself: no connection,
      // DNS, timeout...
      Error.throwWithStackTrace(EventFailure.network, stackTrace);
    }
  }

  static EventFailure _toFailure(PostgrestException error) =>
      switch (error.code) {
        // check_violation: the database rejected the data.
        '23514' => EventFailure.invalidData,
        // .single() found no row: it does not exist or RLS hides it.
        'PGRST116' => EventFailure.notFound,
        // no_data_found, raised by the event functions.
        'P0002' => EventFailure.notFound,
        _ => EventFailure.unknown,
      };
}
