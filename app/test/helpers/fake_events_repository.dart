import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/features/events/data/events_repository.dart';
import 'package:rumbo/features/events/domain/event.dart';
import 'package:rumbo/features/events/domain/event_failure.dart';

/// An event for tests. Dates in 2099 by default, so it is upcoming whatever
/// day the tests run.
Event testEvent({
  String id = 'event-1',
  String title = 'Cena',
  String organizerId = 'user-1',
  DateTime? startsAt,
  DateTime? endsAt,
  bool undated = false,
}) {
  final start = undated ? null : startsAt ?? DateTime.utc(2099, 1, 15, 19);
  return Event(
    id: id,
    organizerId: organizerId,
    title: title,
    inviteCode: 'code-$id',
    startsAt: start,
    endsAt: undated ? null : endsAt ?? start!.add(const Duration(hours: 2)),
  );
}

/// An in-memory [EventsRepository]: the events of the signed-in user.
class FakeEventsRepository extends Fake implements EventsRepository {
  FakeEventsRepository([Iterable<Event> events = const []])
    : events = [...events];

  /// What [fetchMyEvents] returns. Tests can change it between calls.
  List<Event> events;

  /// When set, the next calls throw it.
  EventFailure? failure;

  /// When set, calls wait for it, to see the screens loading.
  Completer<void>? pending;

  /// How many times the list was read.
  int fetches = 0;

  @override
  Future<List<Event>> fetchMyEvents() async {
    fetches++;
    await pending?.future;
    if (failure case final failure?) throw failure;
    return [...events];
  }
}
