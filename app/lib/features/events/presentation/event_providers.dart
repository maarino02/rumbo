import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rumbo/core/presentation/live_notifier.dart';
import 'package:rumbo/features/auth/presentation/auth_state_provider.dart';
import 'package:rumbo/features/events/data/events_repository.dart';
import 'package:rumbo/features/events/domain/event.dart';
import 'package:rumbo/features/events/domain/event_change.dart';
import 'package:rumbo/features/events/domain/event_failure.dart';
import 'package:rumbo/features/events/domain/event_member.dart';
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
    // No need to ask: there is nothing left to load.
    EventDeleted() => throw EventFailure.notFound,
    EventSubscribed() || EventUpdated() => null,
  };

  /// Deleted, or the user was removed from it: RLS does not tell these apart.
  /// Either way the event must leave the screen.
  @override
  bool replacesData(Exception failure) => failure == EventFailure.notFound;
}

/// The members of an event, and the operation that changes the user's answer.
final eventMembersProvider = AsyncNotifierProvider.autoDispose
    .family<EventMembersNotifier, List<EventMember>, String>(
      EventMembersNotifier.new,
    );

class EventMembersNotifier extends AsyncNotifier<List<EventMember>> {
  /// In Riverpod 3 the argument of a family arrives in the constructor.
  EventMembersNotifier(this.eventId);

  final String eventId;

  @override
  Future<List<EventMember>> build() =>
      ref.watch(eventsRepositoryProvider).fetchMembers(eventId);

  /// Saves the user's answer and puts the saved row in the list, without
  /// fetching the whole list again. Throws an `EventFailure` if it cannot;
  /// the list is then left as it was.
  Future<void> setMyRsvp(Rsvp rsvp) async {
    final userId = ref.read(currentUserProvider)?.id;
    final members = state.requireValue;
    final mine = members.firstWhere((member) => member.userId == userId);

    final saved = await ref
        .read(eventsRepositoryProvider)
        .setRsvp(mine.id, rsvp);
    // The screen may have been closed while saving: the notifier is then
    // disposed and its state can no longer be set.
    if (!ref.mounted) return;
    state = AsyncData([
      for (final member in state.requireValue)
        member.id == saved.id ? saved : member,
    ]);
  }

  /// Removes an attendee from the event (only the organizer can) and from
  /// the list. Throws an `EventFailure` if it cannot.
  Future<void> remove(String memberId) async {
    await ref.read(eventsRepositoryProvider).removeMember(memberId);
    if (!ref.mounted) return;
    state = AsyncData([
      for (final member in state.requireValue)
        if (member.id != memberId) member,
    ]);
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
