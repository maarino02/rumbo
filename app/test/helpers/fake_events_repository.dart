import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/features/events/data/events_repository.dart';
import 'package:rumbo/features/events/domain/event.dart';
import 'package:rumbo/features/events/domain/event_change.dart';
import 'package:rumbo/features/events/domain/event_edit.dart';
import 'package:rumbo/features/events/domain/event_failure.dart';
import 'package:rumbo/features/events/domain/event_length.dart';
import 'package:rumbo/features/events/domain/event_member.dart';
import 'package:rumbo/features/events/domain/event_preview.dart';
import 'package:rumbo/features/events/domain/member_role.dart';
import 'package:rumbo/features/events/domain/members_change.dart';
import 'package:rumbo/features/events/domain/rsvp.dart';
import 'package:rumbo/features/places/domain/place.dart';
import 'package:rumbo/features/profile/domain/profile.dart';

import 'fake_profile_repository.dart';

/// An event for tests. Dates in 2099 by default, so it is upcoming whatever
/// day the tests run.
Event testEvent({
  String id = 'event-1',
  String title = 'Cena',
  String organizerId = 'user-1',
  DateTime? startsAt,
  DateTime? endsAt,
  bool openEnded = false,
  bool undated = false,
  Place? place,
  DateTime? cancelledAt,
}) {
  final start = undated ? null : startsAt ?? DateTime.utc(2099, 1, 15, 19);
  return Event(
    id: id,
    organizerId: organizerId,
    title: title,
    inviteCode: 'code-$id',
    startsAt: start,
    endsAt: undated
        ? null
        : endsAt ??
              start!.add(openEnded ? openEndedLength : defaultEventLength),
    openEnded: openEnded,
    place: place,
    cancelledAt: cancelledAt,
  );
}

/// A member for tests. By default, the signed-in user (Ana, `user-1`) as the
/// organizer who is going.
EventMember testMember({
  String id = 'member-1',
  Profile? profile,
  MemberRole role = MemberRole.organizer,
  Rsvp? rsvp = Rsvp.going,
}) => EventMember(
  id: id,
  role: role,
  rsvp: rsvp,
  joinedAt: DateTime.utc(2026, 12, 2),
  profile: profile ?? testProfile,
);

/// An in-memory [EventsRepository]: the events of the signed-in user and
/// their members.
class FakeEventsRepository extends Fake implements EventsRepository {
  FakeEventsRepository([Iterable<Event> events = const []])
    : events = [...events];

  /// What [fetchMyEvents] returns. Tests can change it between calls.
  List<Event> events;

  /// The members of each event, by event id.
  final members = <String, List<EventMember>>{};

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

  /// How many times one event was read.
  int eventFetches = 0;

  /// When set, reading one event waits for it, to see what happens during
  /// a load.
  Completer<void>? fetchEventPending;

  @override
  Future<Event> fetchEvent(String id) async {
    eventFetches++;
    eventCalls.add('fetch');
    await pending?.future;
    await fetchEventPending?.future;
    if (failure case final failure?) throw failure;
    return events.where((e) => e.id == id).firstOrNull ??
        (throw EventFailure.notFound);
  }

  /// Subscriptions to one event opened, event reads and subscriptions
  /// closed, in order: `watch`, `fetch` and `cancel`.
  final eventCalls = <String>[];

  /// Whether a new subscription confirms itself at once, as the server
  /// usually does. When false, the test sends [EventSubscribed] with [emit].
  bool autoSubscribe = true;

  final _subscriptions = <StreamController<EventChange>>[];

  /// How many subscriptions are open.
  int get subscriptions => _subscriptions.length;

  @override
  Stream<EventChange> watchEvent(String id) {
    late final StreamController<EventChange> controller;
    controller = StreamController(
      onListen: () {
        eventCalls.add('watch');
        _subscriptions.add(controller);
        if (autoSubscribe) controller.add(const EventSubscribed());
      },
      onCancel: () {
        eventCalls.add('cancel');
        _subscriptions.remove(controller);
      },
    );
    return controller.stream;
  }

  /// Sends [change] to every open subscription, as Realtime would. It does
  /// not change [events]: change them first if the test needs it.
  void emit(EventChange change) {
    for (final subscription in _subscriptions) {
      subscription.add(change);
    }
  }

  final _memberSubscriptions = <StreamController<MembersChange>>[];

  /// How many subscriptions to the members are open.
  int get memberSubscriptions => _memberSubscriptions.length;

  @override
  Stream<MembersChange> watchMembers(String eventId) {
    late final StreamController<MembersChange> controller;
    controller = StreamController(
      onListen: () {
        _memberSubscriptions.add(controller);
        controller.add(const MembersSubscribed());
      },
      onCancel: () => _memberSubscriptions.remove(controller),
    );
    return controller.stream;
  }

  /// Like [emit], for the members. It does not change [members].
  void emitMembers(MembersChange change) {
    for (final subscription in _memberSubscriptions) {
      subscription.add(change);
    }
  }

  /// How many times the members were read.
  int memberFetches = 0;

  /// When set, reading the members throws it, and nothing else fails.
  EventFailure? membersFailure;

  @override
  Future<List<EventMember>> fetchMembers(String eventId) async {
    memberFetches++;
    await pending?.future;
    if (membersFailure ?? failure case final failure?) throw failure;
    return [...?members[eventId]];
  }

  @override
  Future<EventMember> setRsvp(String memberId, Rsvp rsvp) async {
    await pending?.future;
    if (failure case final failure?) throw failure;
    for (final list in members.values) {
      final index = list.indexWhere((m) => m.id == memberId);
      if (index == -1) continue;
      final member = list[index];
      return list[index] = EventMember(
        id: member.id,
        role: member.role,
        rsvp: rsvp,
        joinedAt: member.joinedAt,
        profile: member.profile,
      );
    }
    throw EventFailure.notFound;
  }

  /// The arguments of the last [update], as the screen sent them.
  ({String id, EventEdit edit})? updated;

  @override
  Future<Event> update(String id, EventEdit edit) async {
    updated = (id: id, edit: edit);
    await pending?.future;
    if (failure case final failure?) throw failure;
    final index = events.indexWhere((e) => e.id == id);
    if (index == -1) throw EventFailure.notFound;
    final current = events[index];
    // Like the database: only the columns sent change.
    final description = edit.description?.trim();
    final dates =
        edit.dates ??
        (
          startsAt: current.startsAt,
          endsAt: current.endsAt,
          openEnded: current.openEnded,
        );
    return events[index] = Event(
      id: id,
      organizerId: current.organizerId,
      title: edit.title?.trim() ?? current.title,
      inviteCode: current.inviteCode,
      description: description == null
          ? current.description
          : description.isEmpty
          ? null
          : description,
      startsAt: dates.startsAt,
      endsAt: dates.endsAt,
      openEnded: dates.openEnded,
      place: edit.place == null ? current.place : edit.place!.value,
    );
  }

  /// The events each invitation code leads to, by code. They may also be in
  /// [events] (the user is already a member) or not.
  final invites = <String, Event>{};

  /// The codes [joinEvent] was called with.
  final joined = <String>[];

  /// The invitation code of each repetition the user may join, by its id.
  final repeatCodes = <String, String>{};

  @override
  Future<String?> repeatInviteCode(String eventId) async {
    await pending?.future;
    if (failure case final failure?) throw failure;
    return repeatCodes[eventId];
  }

  @override
  Future<EventPreview?> previewInvite(String code) async {
    await pending?.future;
    if (failure case final failure?) throw failure;
    final event = invites[code];
    if (event == null) return null;
    return EventPreview(
      title: event.title,
      organizerName: 'Luis',
      isMember: events.any((e) => e.id == event.id),
      startsAt: event.startsAt,
      endsAt: event.endsAt,
      openEnded: event.openEnded,
      placeName: event.place?.name,
    );
  }

  @override
  Future<String> joinEvent(String code) async {
    joined.add(code);
    await pending?.future;
    if (failure case final failure?) throw failure;
    final event = invites[code];
    if (event == null) throw EventFailure.invalidInvite;
    // Like join_event: joining twice changes nothing.
    if (!events.any((e) => e.id == event.id)) {
      events.add(event);
      (members[event.id] ??= []).add(
        testMember(id: 'member-joined', role: MemberRole.attendee, rsvp: null),
      );
    }
    return event.id;
  }

  /// How many times a code was regenerated.
  int regenerations = 0;

  @override
  Future<String> regenerateInviteCode(String eventId) async {
    await pending?.future;
    if (failure case final failure?) throw failure;
    final index = events.indexWhere((e) => e.id == eventId);
    if (index == -1) throw EventFailure.notFound;
    final current = events[index];
    final code = 'regenerated-${++regenerations}';
    events[index] = Event(
      id: current.id,
      organizerId: current.organizerId,
      title: current.title,
      inviteCode: code,
      description: current.description,
      startsAt: current.startsAt,
      endsAt: current.endsAt,
      openEnded: current.openEnded,
      place: current.place,
    );
    return code;
  }

  /// The time of the server, which [cancelEvent] writes.
  DateTime serverNow = DateTime.now();

  @override
  Future<void> cancelEvent(String id) async {
    await pending?.future;
    if (failure case final failure?) throw failure;
    final index = events.indexWhere((e) => e.id == id);
    if (index == -1) throw EventFailure.notFound;
    final current = events[index];
    events[index] = Event(
      id: current.id,
      organizerId: current.organizerId,
      title: current.title,
      inviteCode: current.inviteCode,
      description: current.description,
      startsAt: current.startsAt,
      endsAt: current.endsAt,
      openEnded: current.openEnded,
      place: current.place,
      cancelledAt: serverNow,
    );
  }

  /// When set, deleting the event or a member waits for it after doing it,
  /// as if the answer took longer than the real-time notice.
  Completer<void>? deleteAnswer;

  @override
  Future<void> deleteEvent(String id) async {
    await pending?.future;
    if (failure case final failure?) throw failure;
    final before = events.length;
    events.removeWhere((e) => e.id == id);
    // Like the repository: deleting nothing is notFound.
    if (events.length == before) throw EventFailure.notFound;
    members.remove(id);
    await deleteAnswer?.future;
  }

  @override
  Future<void> removeMember(String memberId) async {
    await pending?.future;
    if (failure case final failure?) throw failure;
    for (final list in members.values) {
      final before = list.length;
      list.removeWhere((m) => m.id == memberId);
      if (list.length < before) return deleteAnswer?.future;
    }
    throw EventFailure.notFound;
  }

  /// The arguments of the last [create], as the screen sent them.
  ({
    String title,
    String? description,
    EventDates dates,
    Place? place,
    String? repeatedFrom,
  })?
  created;

  @override
  Future<Event> create({
    required String title,
    String? description,
    EventDates dates = noDates,
    Place? place,
    String? repeatedFrom,
  }) async {
    created = (
      title: title,
      description: description,
      dates: dates,
      place: place,
      repeatedFrom: repeatedFrom,
    );
    await pending?.future;
    if (failure case final failure?) throw failure;
    // Like the database: trimmed title, generated id and code.
    final event = Event(
      id: 'event-${events.length + 1}',
      organizerId: 'user-1',
      title: title.trim(),
      inviteCode: 'new-code',
      startsAt: dates.startsAt,
      endsAt: dates.endsAt,
      openEnded: dates.openEnded,
      place: place,
    );
    events.add(event);
    // Like the trigger: the creator is the first member.
    members[event.id] = [testMember(id: 'member-of-${event.id}')];
    return event;
  }
}
