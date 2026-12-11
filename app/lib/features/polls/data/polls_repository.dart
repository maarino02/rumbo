import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rumbo/core/data/supabase_client_provider.dart';
import 'package:rumbo/features/polls/domain/poll.dart';
import 'package:rumbo/features/polls/domain/poll_choice.dart';
import 'package:rumbo/features/polls/domain/poll_failure.dart';
import 'package:rumbo/features/polls/domain/poll_kind.dart';
import 'package:rumbo/features/polls/domain/polls_change.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final pollsRepositoryProvider = Provider<PollsRepository>(
  (ref) => PollsRepository(ref.watch(supabaseClientProvider)),
);

/// Reads polls and votes, creates and closes polls, and votes.
///
/// Row-Level Security decides what each user can do: who reads the polls of
/// an event, who opens and closes them, and whether a poll still takes votes.
class PollsRepository {
  PollsRepository(this._client);

  final SupabaseClient _client;

  /// A poll with its options and their votes in one request: PostgREST
  /// follows the foreign keys polls <- poll_options <- poll_votes, and
  /// Row-Level Security filters every level.
  ///
  /// polls and poll_options are joined by two foreign keys (the options of a
  /// poll, and its winner), so `!poll_options_poll_id_kind_fkey` names the
  /// one to follow. Without it PostgREST answers PGRST201, "ambiguous".
  static const _pollColumns =
      'id, event_id, kind, closes_at, closed_at, winning_option_id, '
      'poll_options!poll_options_poll_id_kind_fkey(id, position, '
      'starts_at, ends_at, '
      'place_name, place_lat, place_lng, poll_votes(id, user_id))';

  /// The polls of an event, oldest first.
  Future<List<Poll>> fetchPolls(String eventId) => _guard(() async {
    final rows = await _client
        .from('polls')
        .select(_pollColumns)
        .eq('event_id', eventId)
        // The SDK orders descending unless told otherwise.
        .order('created_at', ascending: true);
    return rows.map(Poll.fromJson).toList();
  });

  /// The changes to the polls of an event, as they happen (ADR-0003).
  ///
  /// Listening opens a Realtime channel and cancelling closes it. The first
  /// change is always [PollsSubscribed], once the server confirms the
  /// subscription: load the polls after it, not before, so that nothing that
  /// happens in between is missed. If the connection drops, the client joins
  /// again on its own and [PollsSubscribed] comes again.
  ///
  /// Realtime checks the read policies before sending an insert or an
  /// update, so only members get them. Deletes cannot be checked nor
  /// filtered: they arrive for every event, carrying only an opaque id.
  Stream<PollsChange> watchPolls(String eventId) {
    // `late`: assigned in onListen, before anything reads it.
    late final RealtimeChannel channel;
    // A StreamController is the writing end of a Stream, like the pair of an
    // asyncio.Queue: the channel callbacks `add` changes, and whoever
    // listens to `stream` receives them.
    late final StreamController<PollsChange> controller;
    controller = StreamController<PollsChange>(
      onListen: () {
        final ofEvent = PostgresChangeFilter(
          type: PostgresChangeFilterType.eq,
          column: 'event_id',
          value: eventId,
        );
        void forward(PostgresChangePayload payload) =>
            controller.add(pollsChangeFrom(payload));

        channel = _client
            .channel('polls:$eventId')
            .onPostgresChanges(
              event: PostgresChangeEvent.insert,
              schema: 'public',
              table: 'poll_votes',
              filter: ofEvent,
              callback: forward,
            )
            .onPostgresChanges(
              event: PostgresChangeEvent.delete,
              schema: 'public',
              table: 'poll_votes',
              callback: forward,
            )
            .onPostgresChanges(
              event: PostgresChangeEvent.insert,
              schema: 'public',
              table: 'polls',
              filter: ofEvent,
              callback: forward,
            )
            .onPostgresChanges(
              event: PostgresChangeEvent.update,
              schema: 'public',
              table: 'polls',
              filter: ofEvent,
              callback: forward,
            )
            .onPostgresChanges(
              event: PostgresChangeEvent.delete,
              schema: 'public',
              table: 'polls',
              callback: forward,
            )
            .subscribe((status, _) {
              // Errors and timeouts are left alone: the client retries, and
              // the data on screen stays until it succeeds.
              if (status == RealtimeSubscribeStatus.subscribed) {
                controller.add(const PollsSubscribed());
              }
            });
      },
      onCancel: () async {
        await _client.removeChannel(channel);
        await controller.close();
      },
    );
    return controller.stream;
  }

  /// Opens a poll of [kind] in an event with [choices], in this order, and
  /// returns its id. Only the organizer can, and only for what the event does
  /// not have yet; the database creates the poll and its options together, or
  /// nothing.
  Future<String> createPoll({
    required String eventId,
    required PollKind kind,
    required DateTime closesAt,
    required List<PollChoice> choices,
  }) {
    assert(
      choices.every((choice) => choice.kind == kind),
      'Every option must be of the kind of the poll',
    );
    return _guard(
      () => _client.rpc<String>(
        'create_poll',
        params: {
          'eid': eventId,
          'kind': kind.dbValue,
          'closes_at': closesAt.toUtc().toIso8601String(),
          'options': [for (final choice in choices) choice.toJson()],
        },
      ),
      // A policy rejected the poll or one of its options.
      forbidden: PollFailure.invalidData,
    );
  }

  /// Votes for an option and returns the vote as saved.
  Future<PollVote> vote(String optionId) => _guard(() async {
    final row = await _client
        .from('poll_votes')
        // user_id comes from its default: the caller.
        .insert({'option_id': optionId})
        .select('id, user_id')
        .single();
    return PollVote.fromJson(row);
  }, forbidden: PollFailure.closed);

  /// Takes back a vote of the user.
  Future<void> unvote(String voteId) => _guard(() async {
    final rows = await _client
        .from('poll_votes')
        .delete()
        .eq('id', voteId)
        .select('id');
    // Row-Level Security hides the vote once its poll is not open: nothing
    // is deleted and nothing fails.
    if (rows.isEmpty) throw PollFailure.closed;
  });

  /// Closes a poll before its time, applying its result to the event. Only
  /// the organizer can; closing a closed poll does nothing.
  Future<void> closeNow(String pollId) => _guard(
    () => _client.rpc<void>('close_poll_now', params: {'pid': pollId}),
  );

  /// Deletes a poll with its options and votes. Only the organizer can.
  Future<void> deletePoll(String pollId) => _guard(() async {
    final rows = await _client
        .from('polls')
        .delete()
        .eq('id', pollId)
        .select('id');
    if (rows.isEmpty) throw PollFailure.notFound;
  });

  /// Runs [action] and turns its errors into a [PollFailure]. [forbidden] is
  /// what a rejection by a policy (`42501`) means for this operation.
  Future<T> _guard<T>(
    Future<T> Function() action, {
    PollFailure forbidden = PollFailure.unknown,
  }) async {
    try {
      return await action();
    } on PollFailure {
      // Already translated (for example, a delete that deleted nothing).
      rethrow;
    } on PostgrestException catch (error, stackTrace) {
      Error.throwWithStackTrace(_toFailure(error, forbidden), stackTrace);
    } on FormatException catch (_, stackTrace) {
      // A row the app cannot read: not a network problem, although
      // FormatException is also an Exception.
      Error.throwWithStackTrace(PollFailure.unknown, stackTrace);
    } on Exception catch (_, stackTrace) {
      // Anything else comes from the HTTP request itself.
      Error.throwWithStackTrace(PollFailure.network, stackTrace);
    }
  }

  /// What a Realtime notice on `polls` or `poll_votes` means for the app.
  ///
  /// A notice it cannot read becomes [PollsChanged]: loading the polls again
  /// is always correct, only slower.
  @visibleForTesting
  static PollsChange pollsChangeFrom(PostgresChangePayload payload) =>
      // A switch on a record of two values, with patterns: a map pattern
      // such as `{'id': final String id}` matches when the key exists and its
      // value is a String, and binds it to `id`. Like a `match` in Python.
      switch ((payload.table, payload.eventType)) {
        ('poll_votes', PostgresChangeEvent.insert) =>
          switch (payload.newRecord) {
            {
              'id': final String id,
              'option_id': final String optionId,
              'user_id': final String userId,
            } =>
              VoteAdded(
                optionId: optionId,
                vote: PollVote(id: id, userId: userId),
              ),
            _ => const PollsChanged(),
          },
        ('poll_votes', PostgresChangeEvent.delete) =>
          switch (payload.oldRecord) {
            {'id': final String id} => VoteRemoved(id),
            _ => const PollsChanged(),
          },
        ('polls', PostgresChangeEvent.delete) => switch (payload.oldRecord) {
          {'id': final String id} => PollRemoved(id),
          _ => const PollsChanged(),
        },
        _ => const PollsChanged(),
      };

  static PollFailure _toFailure(
    PostgrestException error,
    PollFailure forbidden,
  ) => switch (error.code) {
    // insufficient_privilege: a policy rejected the row.
    '42501' => forbidden,
    // check_violation, invalid_parameter_value (the number of options) and
    // unique_violation (a second open poll of the same kind, or a vote
    // that already exists).
    '23514' || '22023' || '23505' => PollFailure.invalidData,
    // no_data_found, raised by close_poll_now(), and "no row" for .single().
    'P0002' || 'PGRST116' => PollFailure.notFound,
    _ => PollFailure.unknown,
  };
}
