import 'package:flutter/foundation.dart';
import 'package:rumbo/features/events/domain/rsvp.dart';

/// Something that happened to the members of an event, as the real-time
/// subscription reports it.
@immutable
sealed class MembersChange {
  const MembersChange();
}

/// The subscription is ready, for the first time or after the connection
/// came back. Changes may have been missed before it, so the members must be
/// loaded again.
final class MembersSubscribed extends MembersChange {
  const MembersSubscribed();

  @override
  bool operator ==(Object other) => other is MembersSubscribed;

  @override
  int get hashCode => (MembersSubscribed).hashCode;

  @override
  String toString() => 'MembersSubscribed()';
}

/// Someone joined. Their name and photo are not in the notice, so the members
/// must be loaded again.
final class MembersChanged extends MembersChange {
  const MembersChanged();

  @override
  bool operator ==(Object other) => other is MembersChanged;

  @override
  int get hashCode => (MembersChanged).hashCode;

  @override
  String toString() => 'MembersChanged()';
}

/// A member answered, or changed their answer.
final class RsvpChanged extends MembersChange {
  const RsvpChanged(this.memberId, this.rsvp);

  final String memberId;
  final Rsvp? rsvp;

  @override
  bool operator ==(Object other) =>
      other is RsvpChanged && other.memberId == memberId && other.rsvp == rsvp;

  @override
  int get hashCode => Object.hash(memberId, rsvp);

  @override
  String toString() => 'RsvpChanged($memberId, $rsvp)';
}

/// A member left or was removed. Deletes cannot be filtered by event, so it
/// may be a member of another event: only the id of the row is known.
final class MemberRemoved extends MembersChange {
  const MemberRemoved(this.memberId);

  final String memberId;

  @override
  bool operator ==(Object other) =>
      other is MemberRemoved && other.memberId == memberId;

  @override
  int get hashCode => memberId.hashCode;

  @override
  String toString() => 'MemberRemoved($memberId)';
}
