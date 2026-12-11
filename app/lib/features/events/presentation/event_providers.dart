import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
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

class EventNotifier extends AsyncNotifier<Event> {
  EventNotifier(this.eventId);

  final String eventId;

  /// How long the first load waits for the real-time subscription. Past it,
  /// the event is loaded anyway: a late confirmation loads it again.
  static const subscribeTimeout = Duration(seconds: 5);

  /// The fetch that is running, if any. A change that arrives meanwhile
  /// marks it to fetch once more when it ends: the event it is reading may
  /// already be old.
  _Fetch? _fetching;

  /// The reload that is running, if any, so that a second one can wait for
  /// it instead of fetching at the same time.
  Future<void>? _reloading;

  /// Subscribes first and loads after (ADR-0003), like the polls.
  @override
  Future<Event> build() async {
    final repository = ref.watch(eventsRepositoryProvider);
    final fetch = _fetching = _Fetch();
    final subscribed = Completer<void>();
    final subscription = repository.watchEvent(eventId).listen((change) {
      if (change is EventSubscribed && !subscribed.isCompleted) {
        subscribed.complete();
      } else {
        _onChange(change);
      }
    });
    final timeout = Timer(subscribeTimeout, () {
      if (!subscribed.isCompleted) subscribed.complete();
    });
    ref
      ..onDispose(subscription.cancel)
      ..onDispose(timeout.cancel);

    await subscribed.future;
    timeout.cancel();
    return _fetch(fetch);
  }

  /// Loads the event again without showing it as loading, and without
  /// closing the subscription. If it fails, the event on screen stays, unless
  /// it no longer exists: then the screen says so.
  Future<void> reload() {
    if (_fetching case final fetch?) {
      fetch.again = true;
      return _reloading ?? Future.value();
    }
    return _reloading = _reload(_fetching = _Fetch());
  }

  Future<void> _reload(_Fetch fetch) async {
    try {
      final event = await _fetch(fetch);
      if (ref.mounted) state = AsyncData(event);
    } on EventFailure catch (failure, stackTrace) {
      // Deleted, or the user was removed from it: RLS does not tell these
      // apart. Any other failure keeps the event (see above).
      if (failure == EventFailure.notFound && ref.mounted) {
        state = AsyncError(failure, stackTrace);
      }
    } finally {
      _reloading = null;
    }
  }

  /// Fetches the event, once more while a change arrives during the fetch.
  Future<Event> _fetch(_Fetch fetch) async {
    try {
      while (true) {
        fetch.again = false;
        final event = await ref
            .read(eventsRepositoryProvider)
            .fetchEvent(eventId);
        if (!fetch.again) return event;
      }
    } finally {
      // Only if no new build has started its own fetch meanwhile.
      if (identical(_fetching, fetch)) _fetching = null;
    }
  }

  void _onChange(EventChange change) {
    if (_fetching case final fetch?) {
      // Also a delete: fetching again then gives notFound.
      fetch.again = true;
      return;
    }
    switch (change) {
      case EventDeleted():
        // No need to ask: there is nothing left to load.
        state = AsyncError(EventFailure.notFound, StackTrace.current);
      case EventSubscribed() || EventUpdated():
        unawaited(reload());
    }
  }
}

/// A fetch of the event in progress, and whether it must fetch once more.
class _Fetch {
  bool again = false;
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
