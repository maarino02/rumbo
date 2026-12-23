import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rumbo/core/data/supabase_client_provider.dart';
import 'package:rumbo/features/notifications/domain/notifications_failure.dart';
import 'package:rumbo/features/notifications/domain/unseen_notification.dart';
import 'package:rumbo/features/polls/domain/poll_kind.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final notificationsRepositoryProvider = Provider<NotificationsRepository>(
  (ref) => NotificationsRepository(ref.watch(supabaseClientProvider)),
);

/// The notifications of the user, for the devices that receive no push
/// (ADR-0006). Row-Level Security only shows each user their own, and only
/// lets them write `seen_at`.
class NotificationsRepository {
  NotificationsRepository(this._client, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final SupabaseClient _client;
  final DateTime Function() _now;

  /// The ones not seen yet, created after [since], oldest first.
  ///
  /// Three requests: the table has no foreign key to `events` or `profiles`
  /// to embed them (its keys point to `event_members`), only to `polls`.
  Future<List<UnseenNotification>> fetchUnseen({required DateTime since}) =>
      _guard(() async {
        final rows = await _client
            .from('notifications')
            .select(
              'id, event_id, kind, actor_id, created_at, '
              'date_changed, place_changed, event_starts_at, repeat_id, '
              'polls(kind, closed_at, winning_option_id)',
            )
            .isFilter('seen_at', null)
            // The number of unread messages already tells about the chat.
            .neq('kind', NotificationKind.chatMessage.dbValue)
            .gte('created_at', since.toUtc().toIso8601String())
            // Without `ascending`, the SDK sorts newest first.
            .order('created_at', ascending: true);
        if (rows.isEmpty) return const [];

        final eventIds = {for (final row in rows) row['event_id'] as String};
        final actorIds = {
          for (final row in rows)
            if (row['actor_id'] case final String id) id,
        };
        final (events, actors) = await (
          _namesOf('events', 'title', eventIds),
          _namesOf('profiles', 'display_name', actorIds),
        ).wait;
        return [
          for (final row in rows)
            // An event the user can no longer see: its notifications are
            // deleted with the membership, but one may be on its way.
            if (events[row['event_id']] case final title?)
              // A kind this version does not know must not hide the others.
              if (NotificationKind.fromDb(row['kind'] as String)
                  case final kind?)
                _toNotification(row, kind, title, actors),
        ];
      });

  /// `id` → [column] of the rows of [table] with those ids.
  Future<Map<String, String>> _namesOf(
    String table,
    String column,
    Set<String> ids,
  ) async {
    if (ids.isEmpty) return const {};
    final rows = await _client
        .from(table)
        .select('id, $column')
        .inFilter('id', ids.toList());
    return {for (final row in rows) row['id'] as String: row[column] as String};
  }

  static UnseenNotification _toNotification(
    Map<String, dynamic> row,
    NotificationKind kind,
    String eventTitle,
    Map<String, String> actors,
  ) {
    final poll = row['polls'] as Map<String, dynamic>?;
    return UnseenNotification(
      id: row['id'] as String,
      eventId: row['event_id'] as String,
      eventTitle: eventTitle,
      kind: kind,
      createdAt: DateTime.parse(row['created_at'] as String),
      pollKind: poll == null ? null : PollKind.fromDb(poll['kind'] as String),
      pollClosed: poll?['closed_at'] != null,
      hasWinner: poll?['winning_option_id'] != null,
      actorName: actors[row['actor_id']],
      dateChanged: row['date_changed'] as bool,
      placeChanged: row['place_changed'] as bool,
      eventStartsAt: switch (row['event_starts_at']) {
        final String value => DateTime.parse(value),
        _ => null,
      },
      repeatId: row['repeat_id'] as String?,
    );
  }

  /// Marks these notifications as seen.
  Future<void> markSeen(Iterable<String> ids) async {
    if (ids.isEmpty) return;
    await _guard(
      () => _client.from('notifications').update(_seen()).inFilter('id', [
        ...ids,
      ]),
    );
  }

  /// Marks as seen everything about an event: the user is looking at it.
  /// Except the chat, which is only seen when it is opened (ADR-0009), and a
  /// repetition, which is about another event (ADR-0010).
  Future<void> markEventSeen(String eventId) => _guard(
    () => _client
        .from('notifications')
        .update(_seen())
        .eq('event_id', eventId)
        .not('kind', 'in', [
          NotificationKind.chatMessage.dbValue,
          NotificationKind.eventRepeated.dbValue,
        ])
        .isFilter('seen_at', null),
  );

  /// The time of the device: it only decides what to show again, and the user
  /// can only change their own rows.
  Map<String, String> _seen() => {'seen_at': _now().toUtc().toIso8601String()};

  Future<T> _guard<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on PostgrestException catch (_, stackTrace) {
      Error.throwWithStackTrace(NotificationsFailure.unknown, stackTrace);
    } on FormatException catch (_, stackTrace) {
      // A row the app cannot read, such as a kind of poll added after this
      // version.
      Error.throwWithStackTrace(NotificationsFailure.unknown, stackTrace);
    } on Exception catch (_, stackTrace) {
      Error.throwWithStackTrace(NotificationsFailure.network, stackTrace);
    }
  }
}
