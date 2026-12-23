import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rumbo/core/data/realtime_changes.dart';
import 'package:rumbo/core/data/supabase_client_provider.dart';
import 'package:rumbo/features/events/domain/event.dart';
import 'package:rumbo/features/events/domain/event_change.dart';
import 'package:rumbo/features/events/domain/event_edit.dart';
import 'package:rumbo/features/events/domain/event_failure.dart';
import 'package:rumbo/features/events/domain/event_member.dart';
import 'package:rumbo/features/events/domain/event_preview.dart';
import 'package:rumbo/features/events/domain/members_change.dart';
import 'package:rumbo/features/events/domain/rsvp.dart';
import 'package:rumbo/features/places/domain/place.dart';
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
      'open_ended, place_name, place_lat, place_lng, invite_code, '
      'cancelled_at';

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

  /// The changes to one event, as they happen, starting with
  /// [EventSubscribed]. See [realtimeChanges].
  Stream<EventChange> watchEvent(String id) => realtimeChanges(
    _client,
    channelName: 'event:$id',
    tables: [
      TableChanges.updates('events', column: 'id', value: id),
      const TableChanges.deletes('events'),
    ],
    subscribed: const EventSubscribed(),
    changeFrom: (payload) => eventChangeFrom(payload, id),
  );

  /// What a Realtime notice on `events` means for the event [eventId], or
  /// `null` if it is about another event.
  ///
  /// A notice it cannot read becomes [EventUpdated]: loading the event again
  /// is always correct, and tells a deleted event by its `notFound`.
  @visibleForTesting
  static EventChange? eventChangeFrom(
    PostgresChangePayload payload,
    String eventId,
  ) => switch (payload.eventType) {
    PostgresChangeEvent.delete => switch (payload.oldRecord) {
      {'id': final String id} => id == eventId ? const EventDeleted() : null,
      _ => const EventUpdated(),
    },
    _ => const EventUpdated(),
  };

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

  /// The changes to the members of an event, as they happen, starting with
  /// [MembersSubscribed]. See [realtimeChanges].
  Stream<MembersChange> watchMembers(String eventId) => realtimeChanges(
    _client,
    channelName: 'members:$eventId',
    tables: [
      TableChanges.inserts('event_members', column: 'event_id', value: eventId),
      TableChanges.updates('event_members', column: 'event_id', value: eventId),
      const TableChanges.deletes('event_members'),
    ],
    subscribed: const MembersSubscribed(),
    changeFrom: membersChangeFrom,
  );

  /// What a Realtime notice on `event_members` means.
  ///
  /// A notice it cannot read becomes [MembersChanged]: loading the members
  /// again is always correct.
  @visibleForTesting
  static MembersChange membersChangeFrom(PostgresChangePayload payload) {
    try {
      return switch ((
        payload.eventType,
        payload.newRecord,
        payload.oldRecord,
      )) {
        // The only column that can change is the answer.
        (
          PostgresChangeEvent.update,
          {'id': final String id, 'rsvp': final String? rsvp},
          _,
        ) =>
          RsvpChanged(id, rsvp == null ? null : Rsvp.fromDb(rsvp)),
        (PostgresChangeEvent.delete, _, {'id': final String id}) =>
          MemberRemoved(id),
        _ => const MembersChanged(),
      };
    } on FormatException {
      return const MembersChanged();
    }
  }

  /// Creates an event organized by the user and returns it. With
  /// [repeatedFrom], it repeats that event, which the user must organize: its
  /// members are told (ADR-0010).
  ///
  /// Only the columns the user may write are sent: the organizer and the
  /// invitation code come from the database.
  Future<Event> create({
    required String title,
    String? description,
    EventDates dates = noDates,
    Place? place,
    String? repeatedFrom,
  }) => _guard(() async {
    final row = await _client
        .from('events')
        .insert({
          ..._editableColumns(title, description, dates, place),
          'repeated_from': ?repeatedFrom,
        })
        .select(_eventColumns)
        .single();
    return Event.fromJson(row);
  });

  /// Changes the columns of an event that [edit] changes, and returns it as
  /// saved. Only its organizer can.
  ///
  /// Only those columns are sent: the organizer is not the only one who
  /// writes the event. Closing a poll gives it the dates or the place, and
  /// sending the ones a form loaded earlier would undo that.
  Future<Event> update(String id, EventEdit edit) => _guard(() async {
    // PostgREST rejects an update without columns.
    assert(!edit.isEmpty, 'Nothing to update');
    final row = await _client
        .from('events')
        .update(_editColumns(edit))
        .eq('id', id)
        .select(_eventColumns)
        .single();
    return Event.fromJson(row);
  });

  /// Cancels an event: its members still see it, and are told. Only its
  /// organizer can, and it cannot be undone.
  Future<void> cancelEvent(String id) =>
      _guard(() => _client.rpc<void>('cancel_event', params: {'eid': id}));

  /// Deletes an event, with its members. Only its organizer can, and not
  /// while others may be waiting for it: see [Event.canBeDeletedAt].
  Future<void> deleteEvent(String id) => _guard(() async {
    final rows = await _client
        .from('events')
        .delete()
        .eq('id', id)
        .select('id');
    _checkDeleted(rows);
  });

  /// Deletes a membership: the user's own (leaving the event) or, for the
  /// organizer, an attendee's (removing them).
  Future<void> removeMember(String memberId) => _guard(() async {
    final rows = await _client
        .from('event_members')
        .delete()
        .eq('id', memberId)
        .select('id');
    _checkDeleted(rows);
  });

  /// Replaces the invitation code of an event, so the old link stops
  /// working, and returns the new one. Only its organizer can: for anyone
  /// else the function answers as if the event did not exist.
  Future<String> regenerateInviteCode(String eventId) => _guard(
    () =>
        _client.rpc<String>('regenerate_invite_code', params: {'eid': eventId}),
  );

  /// What the invitation [code] leads to, or `null` if it leads nowhere
  /// (mistyped, or the link was changed).
  Future<EventPreview?> previewInvite(String code) => _guard(() async {
    // A function that returns a table answers with a list of rows.
    final rows = await _client.rpc<List<dynamic>>(
      'event_preview',
      params: {'code': code},
    );
    return rows.isEmpty
        ? null
        : EventPreview.fromJson(rows.first as Map<String, dynamic>);
  });

  /// The invitation code of the repetition [eventId], for a member of the
  /// event it repeats, or `null` if there is none for the user: cancelled, or
  /// not theirs to join. The database does not tell these apart.
  Future<String?> repeatInviteCode(String eventId) => _guard(
    () => _client.rpc<String?>('event_repeat_code', params: {'eid': eventId}),
  );

  /// Joins the event of the invitation [code] and returns its id. Joining an
  /// event the user already belongs to just returns the id.
  ///
  /// Throws [EventFailure.invalidInvite] if the code leads nowhere.
  Future<String> joinEvent(String code) async {
    try {
      return await _guard(
        () => _client.rpc<String>('join_event', params: {'code': code}),
      );
    } on EventFailure catch (failure) {
      // Here P0002 means a bad code, not a missing event.
      if (failure == EventFailure.notFound) throw EventFailure.invalidInvite;
      rethrow;
    }
  }

  /// Row-Level Security does not reject a delete of a row the user may not
  /// delete: it just deletes nothing. Asking for the deleted ids tells.
  static void _checkDeleted(List<Map<String, dynamic>> rows) {
    if (rows.isEmpty) throw EventFailure.notFound;
  }

  /// The columns the user may write, in the form the database stores them.
  static Map<String, Object?> _editableColumns(
    String title,
    String? description,
    EventDates dates,
    Place? place,
  ) => {
    'title': title.trim(),
    'description': _nullIfBlank(description),
    ..._dateColumns(dates),
    ..._placeColumns(place),
  };

  /// The columns [edit] changes. `if (x case final y?)` adds an entry only
  /// when x is not null; `...` spreads a map into this one, as `**` in Python.
  static Map<String, Object?> _editColumns(EventEdit edit) => {
    if (edit.title case final title?) 'title': title.trim(),
    if (edit.description case final description?)
      'description': _nullIfBlank(description),
    if (edit.dates case final dates?) ..._dateColumns(dates),
    if (edit.place case (:final value)) ..._placeColumns(value),
  };

  static Map<String, Object?> _dateColumns(EventDates dates) => {
    'starts_at': dates.startsAt?.toUtc().toIso8601String(),
    'ends_at': dates.endsAt?.toUtc().toIso8601String(),
    'open_ended': dates.openEnded,
  };

  static Map<String, Object?> _placeColumns(Place? place) => {
    'place_name': _nullIfBlank(place?.name),
    'place_lat': place?.latitude,
    'place_lng': place?.longitude,
  };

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
    } on EventFailure {
      // Already translated (for example, a delete that deleted nothing).
      rethrow;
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
