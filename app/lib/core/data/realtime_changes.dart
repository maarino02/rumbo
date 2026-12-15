import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

/// One kind of change to listen to: an operation on a table, and which rows.
class TableChanges {
  /// New rows whose [column] is [value].
  TableChanges.inserts(
    this.table, {
    required String column,
    required String value,
  }) : event = PostgresChangeEvent.insert,
       filter = _equals(column, value);

  /// Changed rows whose [column] is [value].
  TableChanges.updates(
    this.table, {
    required String column,
    required String value,
  }) : event = PostgresChangeEvent.update,
       filter = _equals(column, value);

  /// Deleted rows, all of them: a delete with a filter never arrives. The
  /// notice only carries the primary key, so whoever reads it must ignore
  /// the rows it does not know.
  const TableChanges.deletes(this.table)
    : event = PostgresChangeEvent.delete,
      filter = null;

  final String table;
  final PostgresChangeEvent event;
  final PostgresChangeFilter? filter;

  static PostgresChangeFilter _equals(String column, String value) =>
      PostgresChangeFilter(
        type: PostgresChangeFilterType.eq,
        column: column,
        value: value,
      );
}

/// The changes to some tables, as they happen (ADR-0003).
///
/// Listening opens a Realtime channel called [channelName] and cancelling
/// closes it. [subscribed] is sent every time the server confirms the
/// subscription: the first time, and again if the connection drops and the
/// client joins on its own. Load the data after it, not before, so that
/// nothing that happens in between is missed.
///
/// [changeFrom] translates each notice, or returns `null` to leave it out.
///
/// Realtime checks the read policies before sending an insert or an update,
/// so only members get them. Deletes cannot be checked nor filtered.
Stream<C> realtimeChanges<C extends Object>(
  SupabaseClient client, {
  required String channelName,
  required List<TableChanges> tables,
  required C subscribed,
  required C? Function(PostgresChangePayload payload) changeFrom,
}) {
  // `late`: assigned in onListen, before anything reads it.
  late final RealtimeChannel channel;
  // A StreamController is the writing end of a Stream, like the pair of an
  // asyncio.Queue: the channel callbacks `add` changes, and whoever listens
  // to `stream` receives them.
  late final StreamController<C> controller;
  controller = StreamController<C>(
    onListen: () {
      void forward(PostgresChangePayload payload) {
        if (changeFrom(payload) case final change?) controller.add(change);
      }

      channel = client.channel(channelName);
      for (final changes in tables) {
        channel.onPostgresChanges(
          event: changes.event,
          schema: 'public',
          table: changes.table,
          filter: changes.filter,
          callback: forward,
        );
      }
      channel.subscribe((status, _) {
        // Errors and timeouts are left alone: the client retries, and the
        // data on screen stays until it succeeds.
        if (status == RealtimeSubscribeStatus.subscribed) {
          controller.add(subscribed);
        }
      });
    },
    onCancel: () async {
      await client.removeChannel(channel);
      await controller.close();
    },
  );
  return controller.stream;
}
