import 'package:flutter/foundation.dart';
import 'package:rumbo/features/events/domain/member_role.dart';
import 'package:rumbo/features/events/domain/rsvp.dart';
import 'package:rumbo/features/profile/domain/profile.dart';

/// A member of an event, with the profile needed to show them: a row of
/// `event_members` with its `profiles` row embedded.
@immutable
class EventMember {
  const EventMember({
    required this.id,
    required this.role,
    required this.joinedAt,
    required this.profile,
    this.rsvp,
  });

  /// Builds a member from a row with the profile embedded under `profile`
  /// (see `EventsRepository`).
  factory EventMember.fromJson(Map<String, dynamic> json) => EventMember(
    id: json['id'] as String,
    role: MemberRole.fromDb(json['role'] as String),
    rsvp: switch (json['rsvp']) {
      null => null,
      final value => Rsvp.fromDb(value as String),
    },
    joinedAt: DateTime.parse(json['joined_at'] as String),
    profile: Profile.fromJson(json['profile'] as Map<String, dynamic>),
  );

  final String id;
  final MemberRole role;

  /// `null` until the member answers.
  final Rsvp? rsvp;
  final DateTime joinedAt;
  final Profile profile;

  String get userId => profile.id;

  /// This member with another answer.
  EventMember withRsvp(Rsvp? rsvp) => EventMember(
    id: id,
    role: role,
    rsvp: rsvp,
    joinedAt: joinedAt,
    profile: profile,
  );

  @override
  bool operator ==(Object other) =>
      other is EventMember &&
      other.id == id &&
      other.role == role &&
      other.rsvp == rsvp &&
      other.joinedAt == joinedAt &&
      other.profile == profile;

  @override
  int get hashCode => Object.hash(id, role, rsvp, joinedAt, profile);

  @override
  String toString() =>
      'EventMember(id: $id, role: $role, rsvp: $rsvp, profile: $profile)';
}
