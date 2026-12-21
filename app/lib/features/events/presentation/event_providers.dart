import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rumbo/core/presentation/live_notifier.dart';
import 'package:rumbo/features/auth/presentation/auth_state_provider.dart';
import 'package:rumbo/features/events/data/events_repository.dart';
import 'package:rumbo/features/events/domain/event.dart';
import 'package:rumbo/features/events/domain/event_change.dart';
import 'package:rumbo/features/events/domain/event_failure.dart';
import 'package:rumbo/features/events/domain/event_member.dart';
import 'package:rumbo/features/events/domain/members_change.dart';
import 'package:rumbo/features/events/domain/rsvp.dart';

/// One event, by id, kept up to date in real time.
///
/// `family`: one provider per id, like a function whose result is cached per
/// argument. `autoDispose`: the data is dropped and the subscription closed
/// when no screen uses it, so opening the event again fetches it fresh.
final eventProvider = AsyncNotifierProvider.autoDispose
    .family<EventNotifier, Event, String>(EventNotifier.new);

class EventNotifier extends LiveNotifier<Event, EventChange> {
  EventNotifier(this.eventId);

  final String eventId;

  static const subscribeTimeout = LiveNotifier.subscribeTimeout;

  /// Whether the user is leaving or deleting the event. The notices about it
  /// may come before the answer of the server: they must not replace the
  /// event with "it no longer exists" while the screen is about to close.
  bool _leaving = false;

  @override
  Stream<EventChange> watchChanges() =>
      ref.watch(eventsRepositoryProvider).watchEvent(eventId);

  @override
  Future<Event> fetch() =>
      ref.read(eventsRepositoryProvider).fetchEvent(eventId);

  @override
  bool isSubscribed(EventChange change) => change is EventSubscribed;

  @override
  Event? apply(Event data, EventChange change) => switch (change) {
    EventDeleted() when _leaving => data,
    // No need to ask: there is nothing left to load.
    EventDeleted() => throw EventFailure.notFound,
    EventSubscribed() || EventUpdated() => null,
  };

  /// Deleted, or the user was removed from it: RLS does not tell these apart.
  /// Either way the event must leave the screen.
  @override
  bool replacesData(Exception failure) => failure == EventFailure.notFound;

  @override
  Future<void> reload() => _leaving ? Future.value() : super.reload();

  /// Cancels the event and shows it without waiting for the notice. Throws an
  /// `EventFailure` if it cannot.
  Future<void> cancel() async {
    await ref.read(eventsRepositoryProvider).cancelEvent(eventId);
    if (ref.mounted) await reload();
  }

  /// Deletes the event for everybody. Throws an `EventFailure` if it cannot.
  Future<void> delete() =>
      _leave(() => ref.read(eventsRepositoryProvider).deleteEvent(eventId));

  /// Takes the user out of the event; [memberId] is their own row. Throws an
  /// `EventFailure` if it cannot.
  Future<void> leave(String memberId) =>
      _leave(() => ref.read(eventsRepositoryProvider).removeMember(memberId));

  Future<void> _leave(Future<void> Function() action) async {
    _leaving = true;
    try {
      await action();
    } on EventFailure {
      _leaving = false;
      // It may have worked even so (the answer was lost, for example), and
      // its notice was ignored.
      if (ref.mounted) unawaited(reload());
      rethrow;
    }
  }
}

/// The members of an event, kept up to date in real time, and the operations
/// that change them: the user's answer and, for the organizer, removing
/// attendees.
final eventMembersProvider = AsyncNotifierProvider.autoDispose
    .family<EventMembersNotifier, List<EventMember>, String>(
      EventMembersNotifier.new,
    );

class EventMembersNotifier
    extends LiveNotifier<List<EventMember>, MembersChange> {
  /// In Riverpod 3 the argument of a family arrives in the constructor.
  EventMembersNotifier(this.eventId);

  final String eventId;

  @override
  Stream<MembersChange> watchChanges() =>
      ref.watch(eventsRepositoryProvider).watchMembers(eventId);

  @override
  Future<List<EventMember>> fetch() =>
      ref.read(eventsRepositoryProvider).fetchMembers(eventId);

  @override
  bool isSubscribed(MembersChange change) => change is MembersSubscribed;

  @override
  List<EventMember>? apply(List<EventMember> data, MembersChange change) {
    switch (change) {
      case RsvpChanged(:final memberId, :final rsvp):
        final index = data.indexWhere((m) => m.id == memberId);
        // Someone who joined and is not in the list yet.
        if (index == -1) return null;
        if (data[index].rsvp == rsvp) return data;
        return [...data]..[index] = data[index].withRsvp(rsvp);
      case MemberRemoved(:final memberId):
        // Most deletes are of other events: the list must stay the same.
        if (!data.any((m) => m.id == memberId)) return data;
        return [
          for (final member in data)
            if (member.id != memberId) member,
        ];
      case MembersSubscribed() || MembersChanged():
        return null;
    }
  }

  /// If the one removed is the user, the event is no longer theirs to see:
  /// loading it again says so.
  @override
  void onChange(MembersChange change) {
    final mine = _mine;
    super.onChange(change);
    if (mine != null && change == MemberRemoved(mine.id)) {
      unawaited(ref.read(eventProvider(eventId).notifier).reload());
    }
  }

  EventMember? get _mine {
    final userId = ref.read(currentUserProvider)?.id;
    return state.value?.where((m) => m.userId == userId).firstOrNull;
  }

  /// Saves the user's answer and shows it without waiting for the real-time
  /// notice. Throws an `EventFailure` if it cannot; the list is then left as
  /// it was.
  Future<void> setMyRsvp(Rsvp rsvp) async {
    final saved = await ref
        .read(eventsRepositoryProvider)
        .setRsvp(_mine!.id, rsvp);
    // The screen may have been closed while saving: the notifier is then
    // disposed and its state can no longer be set.
    if (!ref.mounted) return;
    onChange(RsvpChanged(saved.id, saved.rsvp));
  }

  /// Removes an attendee from the event (only the organizer can) and from
  /// the list. Throws an `EventFailure` if it cannot.
  Future<void> remove(String memberId) async {
    await ref.read(eventsRepositoryProvider).removeMember(memberId);
    if (!ref.mounted) return;
    onChange(MemberRemoved(memberId));
  }
}

/// A short count of the answers, like `3 van · 1 quizá · 2 sin responder`.
/// Answers nobody gave are left out.
String rsvpSummary(Iterable<EventMember> members) {
  int count(Rsvp? rsvp) => members.where((m) => m.rsvp == rsvp).length;
  final going = count(Rsvp.going);
  final maybe = count(Rsvp.maybe);
  final notGoing = count(Rsvp.notGoing);
  final unanswered = count(null);
  return [
    if (going > 0) '$going ${going == 1 ? 'va' : 'van'}',
    if (maybe > 0) '$maybe quizá',
    if (notGoing > 0) '$notGoing no ${notGoing == 1 ? 'va' : 'van'}',
    if (unanswered > 0) '$unanswered sin responder',
  ].join(' · ');
}
