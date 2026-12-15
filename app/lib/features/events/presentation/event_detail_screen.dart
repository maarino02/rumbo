import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/app/routes.dart';
import 'package:rumbo/core/clock_provider.dart';
import 'package:rumbo/core/config/web_url_provider.dart';
import 'package:rumbo/core/presentation/widgets/confirm_dialog.dart';
import 'package:rumbo/core/presentation/widgets/form_error_message.dart';
import 'package:rumbo/features/auth/presentation/auth_state_provider.dart';
import 'package:rumbo/features/events/data/events_repository.dart';
import 'package:rumbo/features/events/domain/event.dart';
import 'package:rumbo/features/events/domain/event_failure.dart';
import 'package:rumbo/features/events/domain/event_member.dart';
import 'package:rumbo/features/events/domain/member_role.dart';
import 'package:rumbo/features/events/domain/rsvp.dart';
import 'package:rumbo/features/events/presentation/event_dates.dart';
import 'package:rumbo/features/events/presentation/event_failure_message.dart';
import 'package:rumbo/features/events/presentation/event_place_map.dart';
import 'package:rumbo/features/events/presentation/event_providers.dart';
import 'package:rumbo/features/events/presentation/invitation.dart';
import 'package:rumbo/features/events/presentation/my_events_provider.dart';
import 'package:rumbo/features/locations/domain/location_window.dart';
import 'package:rumbo/features/locations/presentation/location_providers.dart';
import 'package:rumbo/features/locations/presentation/on_my_way_card.dart';
import 'package:rumbo/features/polls/domain/poll_kind.dart';
import 'package:rumbo/features/polls/presentation/event_polls.dart';
import 'package:rumbo/features/polls/presentation/poll_providers.dart';
import 'package:rumbo/features/profile/presentation/widgets/profile_avatar.dart';

/// One event: its data, the user's answer and who is coming.
class EventDetailScreen extends ConsumerWidget {
  const EventDetailScreen({required this.eventId, super.key});

  final String eventId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final event = ref.watch(eventProvider(eventId));
    // A deleted event keeps its last value (see below): not for the bar.
    final shown = switch (event) {
      AsyncError(error: EventFailure.notFound) => null,
      _ => event.value,
    };
    return Scaffold(
      appBar: AppBar(
        title: Text(shown?.title ?? ''),
        actions: [if (shown != null) _EventMenu(shown)],
      ),
      body: SafeArea(
        child: switch (event) {
          // Deleted, removed from it or never existed: RLS does not tell
          // these apart, and neither does the screen. Before the value: an
          // error after a value keeps it, as the event was on screen.
          AsyncError(error: EventFailure.notFound) => const _NotFound(),
          AsyncValue(:final value?) => RefreshIndicator(
            // All the requests at once; the indicator spins until they end.
            onRefresh: () => Future.wait([
              // Not refresh: that would close and open the real-time
              // channels.
              ref.read(eventProvider(eventId).notifier).reload(),
              ref.read(eventMembersProvider(eventId).notifier).reload(),
              ref.read(eventPollsProvider(eventId).notifier).reload(),
              // Only used while the window is open.
              if (LocationWindow.of(value)
                      ?.isOpenAt(ref.read(clockProvider)()) ??
                  false)
                ref.read(liveLocationsProvider(eventId).notifier).reload(),
            ]),
            child: _EventContent(value),
          ),
          AsyncError() => _LoadError(
            onRetry: () => ref.invalidate(eventProvider(eventId)),
          ),
          _ => const Center(child: CircularProgressIndicator()),
        },
      ),
    );
  }
}

enum _EventAction { edit, changeLink, delete, leave }

/// The ⋮ menu of the event: edit and delete for the organizer, leave for an
/// attendee.
class _EventMenu extends ConsumerWidget {
  const _EventMenu(this.event);

  final Event event;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userId = ref.watch(currentUserProvider)?.id;
    final isOrganizer = event.organizerId == userId;
    // Leaving needs the id of the user's own row, so the menu of an
    // attendee waits for the members.
    final mine = ref
        .watch(eventMembersProvider(event.id))
        .value
        ?.where((m) => m.userId == userId)
        .firstOrNull;
    if (!isOrganizer && mine == null) return const SizedBox.shrink();

    return PopupMenuButton<_EventAction>(
      tooltip: 'Más opciones',
      onSelected: (action) => switch (action) {
        _EventAction.edit => context.go(AppRoutes.editEvent(event.id)),
        _EventAction.changeLink => _changeLink(context, ref),
        _EventAction.delete => _delete(context, ref),
        _EventAction.leave => _leave(context, ref, mine!),
      },
      itemBuilder: (context) => [
        if (isOrganizer) ...const [
          PopupMenuItem(value: _EventAction.edit, child: Text('Editar')),
          PopupMenuItem(
            value: _EventAction.changeLink,
            child: Text('Cambiar enlace'),
          ),
          PopupMenuItem(
            value: _EventAction.delete,
            child: Text('Borrar quedada'),
          ),
        ] else
          const PopupMenuItem(
            value: _EventAction.leave,
            child: Text('Abandonar quedada'),
          ),
      ],
    );
  }

  Future<void> _changeLink(BuildContext context, WidgetRef ref) async {
    final confirmed = await confirmAction(
      context,
      title: '¿Cambiar el enlace?',
      message:
          'El anterior dejará de funcionar. Quien ya se haya unido seguirá '
          'en la quedada.',
      confirmLabel: 'Cambiar',
    );
    if (!confirmed || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(eventsRepositoryProvider).regenerateInviteCode(event.id);
    } on EventFailure catch (failure) {
      messenger.showSnackBar(
        SnackBar(content: Text(eventFailureMessage(failure))),
      );
      return;
    }
    messenger.showSnackBar(const SnackBar(content: Text('Enlace cambiado')));
    // The event is fetched again, with the new code in the link, without
    // waiting for the real-time notice.
    if (context.mounted) {
      unawaited(ref.read(eventProvider(event.id).notifier).reload());
    }
  }

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final confirmed = await confirmAction(
      context,
      title: '¿Borrar la quedada?',
      message: 'Se borrará para todos los miembros y no se puede deshacer.',
      confirmLabel: 'Borrar',
    );
    if (!confirmed || !context.mounted) return;
    await _leaveScreen(
      context,
      ref,
      ref.read(eventProvider(event.id).notifier).delete(),
      done: 'Quedada borrada',
    );
  }

  Future<void> _leave(
    BuildContext context,
    WidgetRef ref,
    EventMember mine,
  ) async {
    final confirmed = await confirmAction(
      context,
      title: '¿Abandonar la quedada?',
      message: 'Para volver necesitarás el enlace de invitación.',
      confirmLabel: 'Abandonar',
    );
    if (!confirmed || !context.mounted) return;
    await _leaveScreen(
      context,
      ref,
      ref.read(eventProvider(event.id).notifier).leave(mine.id),
      done: 'Has abandonado la quedada',
    );
  }

  /// Waits for [action] and, if it worked, goes to the home screen with the
  /// list fetched again. If it failed, the user stays here and sees why.
  static Future<void> _leaveScreen(
    BuildContext context,
    WidgetRef ref,
    Future<void> action, {
    required String done,
  }) async {
    // Taken before the await: the app-wide messenger outlives this screen.
    final messenger = ScaffoldMessenger.of(context);
    try {
      await action;
    } on EventFailure catch (failure) {
      messenger.showSnackBar(
        SnackBar(content: Text(eventFailureMessage(failure))),
      );
      return;
    }
    messenger.showSnackBar(SnackBar(content: Text(done)));
    if (!context.mounted) return;
    ref.invalidate(myEventsProvider);
    context.go(AppRoutes.home);
  }
}

class _EventContent extends ConsumerWidget {
  const _EventContent(this.event);

  final Event event;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final members = ref.watch(eventMembersProvider(event.id));
    // Empty while loading or if it failed: the header then says "por
    // decidir", and the polls section shows its own state.
    final pollsValue = ref.watch(eventPollsProvider(event.id)).value;
    final polls = pollsValue ?? const [];
    // The organizer can open a poll for what the event lacks, as the database
    // allows. Not until the polls are loaded: an open one would make the
    // database reject a second one.
    final canPropose =
        pollsValue != null &&
        event.organizerId == ref.watch(currentUserProvider)?.id;
    final proposeDates =
        canPropose &&
        event.startsAt == null &&
        !isDeciding(polls, PollKind.date);
    final proposePlaces =
        canPropose && event.place == null && !isDeciding(polls, PollKind.place);
    final place = event.place;
    final placeName = place?.name;
    final description = event.description;
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 8),
      children: [
        ListTile(
          leading: const Icon(Icons.event),
          title: Text(
            event.startsAt == null && isDeciding(polls, PollKind.date)
                ? 'Fecha en votación'
                : formatEventDates(
                    event.startsAt,
                    event.endsAt,
                    DateTime.now(),
                    openEnded: event.openEnded,
                  ),
          ),
          trailing: proposeDates
              ? TextButton(
                  onPressed: () => context.go(
                    AppRoutes.newPoll(event.id, PollKind.date.dbValue),
                  ),
                  child: const Text('Proponer fechas'),
                )
              : null,
        ),
        if (placeName != null)
          ListTile(leading: const Icon(Icons.place), title: Text(placeName))
        else if (place == null && isDeciding(polls, PollKind.place))
          const ListTile(
            leading: Icon(Icons.place),
            title: Text('Sitio en votación'),
          )
        else if (proposePlaces)
          ListTile(
            leading: const Icon(Icons.place),
            title: const Text('Sitio por decidir'),
            trailing: TextButton(
              onPressed: () => context.go(
                AppRoutes.newPoll(event.id, PollKind.place.dbValue),
              ),
              child: const Text('Proponer sitios'),
            ),
          ),
        if (place != null && place.hasCoordinates)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            // Rounded corners like the cards of the app; clipping also keeps
            // the tiles inside them.
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: EventPlaceMap(place),
            ),
          ),
        if (description != null)
          ListTile(leading: const Icon(Icons.notes), title: Text(description)),
        OnMyWayCard(event: event, members: members.value ?? const []),
        EventPolls(
          eventId: event.id,
          organizerId: event.organizerId,
          // Who voted, by user id: the members are already loaded.
          profiles: {
            for (final member in members.value ?? const <EventMember>[])
              member.profile.id: member.profile,
          },
        ),
        const Divider(),
        _Invite(event),
        const Divider(),
        switch (members) {
          AsyncValue(:final value?) => _Members(
            eventId: event.id,
            members: value,
          ),
          AsyncError() => _LoadError(
            onRetry: () => ref.invalidate(eventMembersProvider(event.id)),
          ),
          _ => const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          ),
        },
      ],
    );
  }
}

class _Members extends ConsumerWidget {
  const _Members({required this.eventId, required this.members});

  final String eventId;
  final List<EventMember> members;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final userId = ref.watch(currentUserProvider)?.id;
    final organizer = members
        .where((m) => m.role == MemberRole.organizer)
        .firstOrNull;
    final mine = members.where((m) => m.userId == userId).firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (organizer != null)
          ListTile(
            leading: const Icon(Icons.person),
            title: Text('Organiza ${organizer.profile.displayName}'),
          ),
        if (mine != null) _MyAnswer(eventId: eventId, mine: mine),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: Semantics(
            header: true,
            child: Text(
              'Quién viene',
              style: theme.textTheme.titleSmall?.copyWith(
                color: theme.colorScheme.primary,
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(rsvpSummary(members)),
        ),
        for (final member in members)
          ListTile(
            leading: ProfileAvatar(profile: member.profile),
            title: Text(member.profile.displayName),
            subtitle: Text(
              [
                if (member.role == MemberRole.organizer) 'Organizador',
                _answerText(member.rsvp),
              ].join(' · '),
            ),
            // The organizer can remove attendees (never themselves).
            trailing:
                organizer?.userId == userId &&
                    member.role == MemberRole.attendee
                ? _RemoveMemberButton(eventId: eventId, member: member)
                : null,
          ),
      ],
    );
  }

  static String _answerText(Rsvp? rsvp) => switch (rsvp) {
    Rsvp.going => 'Va',
    Rsvp.maybe => 'Quizá',
    Rsvp.notGoing => 'No va',
    null => 'Sin responder',
  };
}

/// "Are you going?", with the three answers. Waits for the server: the
/// buttons are disabled while saving, and on failure the answer stays as it
/// was and the error is shown.
class _MyAnswer extends ConsumerStatefulWidget {
  const _MyAnswer({required this.eventId, required this.mine});

  final String eventId;
  final EventMember mine;

  @override
  ConsumerState<_MyAnswer> createState() => _MyAnswerState();
}

class _MyAnswerState extends ConsumerState<_MyAnswer> {
  var _saving = false;
  EventFailure? _failure;

  Future<void> _answer(Rsvp rsvp) async {
    setState(() {
      _saving = true;
      _failure = null;
    });
    try {
      await ref
          .read(eventMembersProvider(widget.eventId).notifier)
          .setMyRsvp(rsvp);
    } on EventFailure catch (failure) {
      if (mounted) setState(() => _failure = failure);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final current = widget.mine.rsvp;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('¿Vas?'),
          const SizedBox(height: 8),
          SegmentedButton<Rsvp>(
            segments: const [
              ButtonSegment(value: Rsvp.going, label: Text('Voy')),
              ButtonSegment(value: Rsvp.maybe, label: Text('Quizá')),
              ButtonSegment(value: Rsvp.notGoing, label: Text('No voy')),
            ],
            selected: {?current},
            // Nothing is selected until the user answers.
            emptySelectionAllowed: true,
            showSelectedIcon: false,
            // null disables the buttons while saving. Tapping the selected
            // answer again would empty the selection: there is no "no answer"
            // to go back to, so that is ignored.
            onSelectionChanged: _saving
                ? null
                : (selection) {
                    if (selection.isNotEmpty) _answer(selection.first);
                  },
          ),
          if (_failure case final failure?) ...[
            const SizedBox(height: 8),
            FormErrorMessage(eventFailureMessage(failure)),
          ],
        ],
      ),
    );
  }
}

/// The invitation link, for every member: anyone in the event can invite.
class _Invite extends ConsumerWidget {
  const _Invite(this.event);

  final Event event;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final webUrl = ref.watch(webUrlProvider);
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Invita con este enlace:'),
          const SizedBox(height: 4),
          // Selectable, so it can also be copied by hand.
          SelectableText(
            inviteLink(webUrl, event.inviteCode),
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          FilledButton.tonalIcon(
            onPressed: () => _copy(context, webUrl),
            icon: const Icon(Icons.copy),
            label: const Text('Copiar invitación'),
          ),
        ],
      ),
    );
  }

  Future<void> _copy(BuildContext context, String webUrl) async {
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: inviteMessage(webUrl, event)));
    messenger.showSnackBar(const SnackBar(content: Text('Invitación copiada')));
  }
}

class _RemoveMemberButton extends ConsumerWidget {
  const _RemoveMemberButton({required this.eventId, required this.member});

  final String eventId;
  final EventMember member;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // A real value: an item whose value is null counts as cancelling the
    // menu, and onSelected would never be called.
    return PopupMenuButton<bool>(
      tooltip: 'Opciones de ${member.profile.displayName}',
      onSelected: (_) => _remove(context, ref),
      itemBuilder: (context) => const [
        PopupMenuItem(value: true, child: Text('Quitar de la quedada')),
      ],
    );
  }

  Future<void> _remove(BuildContext context, WidgetRef ref) async {
    final name = member.profile.displayName;
    final confirmed = await confirmAction(
      context,
      title: '¿Quitar a $name?',
      message:
          'Dejará de ver la quedada. Podrá volver a unirse con el enlace de '
          'invitación mientras no lo cambies.',
      confirmLabel: 'Quitar',
    );
    if (!confirmed || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(eventMembersProvider(eventId).notifier).remove(member.id);
    } on EventFailure catch (failure) {
      messenger.showSnackBar(
        SnackBar(content: Text(eventFailureMessage(failure))),
      );
    }
  }
}

class _NotFound extends StatelessWidget {
  const _NotFound();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Esta quedada no existe o ya no tienes acceso.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => context.go(AppRoutes.home),
              child: const Text('Volver al inicio'),
            ),
          ],
        ),
      ),
    );
  }
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('No hemos podido cargar la quedada.'),
          const SizedBox(height: 16),
          FilledButton(onPressed: onRetry, child: const Text('Reintentar')),
        ],
      ),
    );
  }
}
