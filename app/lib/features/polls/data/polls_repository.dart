import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rumbo/core/data/supabase_client_provider.dart';
import 'package:rumbo/features/polls/domain/poll.dart';
import 'package:rumbo/features/polls/domain/poll_choice.dart';
import 'package:rumbo/features/polls/domain/poll_failure.dart';
import 'package:rumbo/features/polls/domain/poll_kind.dart';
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
