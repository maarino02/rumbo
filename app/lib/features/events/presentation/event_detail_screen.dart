import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/app/routes.dart';
import 'package:rumbo/core/clock_provider.dart';
import 'package:rumbo/core/config/web_url_provider.dart';
import 'package:rumbo/core/now_provider.dart';
import 'package:rumbo/core/presentation/link_launcher.dart';
import 'package:rumbo/core/presentation/widgets/confirm_dialog.dart';
import 'package:rumbo/core/presentation/widgets/form_error_message.dart';
import 'package:rumbo/features/auth/presentation/auth_state_provider.dart';
import 'package:rumbo/features/chat/presentation/chat_card.dart';
import 'package:rumbo/features/chat/presentation/chat_provider.dart';
import 'package:rumbo/features/events/data/events_repository.dart';
import 'package:rumbo/features/events/domain/event.dart';
import 'package:rumbo/features/events/domain/event_failure.dart';
import 'package:rumbo/features/events/domain/event_member.dart';
import 'package:rumbo/features/events/domain/member_role.dart';
import 'package:rumbo/features/events/domain/rsvp.dart';
import 'package:rumbo/features/events/presentation/event_dates.dart';
import 'package:rumbo/features/events/presentation/event_failure_message.dart';
import 'package:rumbo/features/events/presentation/event_links.dart';
import 'package:rumbo/features/events/presentation/event_not_found.dart';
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
    // The home screen keeps its list: without this, it would still announce
    // the event after going back.
    ref.listen(eventProvider(eventId), (previous, next) {
      if ((next.value?.isCancelled ?? false) &&
          !(previous?.value?.isCancelled ?? false)) {
        ref.invalidate(myEventsProvider);
      }
    });
    // A deleted event keeps its last value (see below): not for the bar.
    final shown = switch (event) {
      AsyncValue(error: EventFailure.notFound) => null,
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
          AsyncValue(error: EventFailure.notFound) => const EventNotFound(),
          AsyncValue(:final value?) => RefreshIndicator(
            // All the requests at once; the indicator spins until they end.
            onRefresh: () => Future.wait([
              // Not refresh: that would close and open the real-time
              // channels.
              ref.read(eventProvider(eventId).notifier).reload(),
              ref.read(eventMembersProvider(eventId).notifier).reload(),
              ref.read(eventPollsProvider(eventId).notifier).reload(),
              ref.read(chatProvider(eventId).notifier).reload(),
              // Only used while the window is open.
              if (LocationWindow.of(value)
                      ?.isOpenAt(ref.read(clockProvider)()) ??
                  false)
                ref.read(liveLocationsProvider(eventId).notifier).reload(),
            ]),
            child: _EventContent(value),
          ),
          AsyncValue(hasError: true) => _LoadError(
            onRetry: () => ref.invalidate(eventProvider(eventId)),
          ),
          _ => const Center(child: CircularProgressIndicator()),
        },
      ),
    );
  }
}

enum _EventAction { edit, changeLink, repeat, cancel, delete, leave }

/// The ⋮ menu of the event: edit, repeat, and cancel or delete, for the
/// organizer; leave, for an attendee. It only offers what the database would accept.
class _EventMenu extends ConsumerWidget {
  const _EventMenu(this.event);

  final Event event;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userId = ref.watch(currentUserProvider)?.id;
    final isOrganizer = event.organizerId == userId;
    // Leaving needs the id of the user's own row, so the menu of an
    // attendee waits for the members.
    final members = ref.watch(eventMembersProvider(event.id)).value;
    final mine = members?.where((m) => m.userId == userId).firstOrNull;
    final now = ref.watch(nowProvider);
    // Whether it can be deleted depends on who else is in it, so this waits
    // for the members too.
    final canDelete =
        members != null &&
        event.canBeDeletedAt(now, hasAttendees: _hasAttendees(members));
    final actions = [
      if (isOrganizer) ...[
        if (!event.isCancelled) ...[
          (_EventAction.edit, 'Editar'),
          (_EventAction.changeLink, 'Cambiar enlace'),
        ],
        // Also once it is over or cancelled: it is the next one that matters.
        (_EventAction.repeat, 'Repetir quedada'),
        if (canDelete)
          (_EventAction.delete, 'Borrar quedada')
        else if (members != null && !event.isCancelled)
          (_EventAction.cancel, 'Cancelar quedada'),
      ] else if (mine != null)
        (_EventAction.leave, 'Abandonar quedada'),
    ];
    if (actions.isEmpty) return const SizedBox.shrink();

    return PopupMenuButton<_EventAction>(
      tooltip: 'Más opciones',
      onSelected: (action) => switch (action) {
        _EventAction.edit => context.go(AppRoutes.editEvent(event.id)),
        _EventAction.changeLink => _changeLink(context, ref),
        _EventAction.repeat => context.go(AppRoutes.repeatEvent(event.id)),
        _EventAction.cancel => _cancel(context, ref),
        _EventAction.delete => _delete(context, ref),
        _EventAction.leave => _leave(context, ref, mine!),
      },
      itemBuilder: (context) => [
        for (final (action, label) in actions)
          PopupMenuItem(value: action, child: Text(label)),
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

  Future<void> _cancel(BuildContext context, WidgetRef ref) async {
    final confirmed = await confirmAction(
      context,
      title: '¿Cancelar la quedada?',
      message: 'Avisaremos a todos los miembros. No se puede deshacer.',
      confirmLabel: 'Cancelar quedada',
      dismissLabel: 'Volver',
    );
    if (!confirmed || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(eventProvider(event.id).notifier).cancel();
    } on EventFailure catch (failure) {
      messenger.showSnackBar(
        SnackBar(content: Text(eventFailureMessage(failure))),
      );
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

bool _hasAttendees(List<EventMember> members) =>
    members.any((member) => member.role == MemberRole.attendee);

/// Says that the event was cancelled, above everything else.
class _CancelledBanner extends StatelessWidget {
  const _CancelledBanner({this.deletableFrom});

  /// When the user can delete it, or `null` if there is nothing to say.
  final DateTime? deletableFrom;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      color: colors.errorContainer,
      child: ListTile(
        textColor: colors.onErrorContainer,
        iconColor: colors.onErrorContainer,
        leading: const Icon(Icons.event_busy),
        title: const Text('Cancelada'),
        subtitle: Text(
          [
            'El chat sigue abierto.',
            if (deletableFrom case final date?)
              'Podrás borrarla desde el '
                  '${formatEventDateTime(date, DateTime.now())}.',
          ].join(' '),
        ),
      ),
    );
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
    final isOrganizer = event.organizerId == ref.watch(currentUserProvider)?.id;
    final canPropose = pollsValue != null && isOrganizer && !event.isCancelled;
    final proposeDates =
        canPropose &&
        event.startsAt == null &&
        !isDeciding(polls, PollKind.date);
    final proposePlaces =
        canPropose && event.place == null && !isDeciding(polls, PollKind.place);
    final place = event.place;
    final placeName = place?.name;
    final description = event.description;
    final cancelledAt = event.cancelledAt;
    // A place with only a name cannot be found on a map.
    final routable =
        place != null && place.hasCoordinates && cancelledAt == null;
    final openLink = ref.read(linkLauncherProvider);
    final mustWait =
        isOrganizer &&
        members.value != null &&
        !event.canBeDeletedAt(
          ref.watch(nowProvider),
          hasAttendees: _hasAttendees(members.value!),
        );
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 8),
      children: [
        if (cancelledAt != null)
          _CancelledBanner(
            deletableFrom: mustWait
                ? cancelledAt.add(Event.cancelledFor)
                : null,
          ),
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
              : event.startsAt != null && cancelledAt == null
              ? TextButton(
                  onPressed: () =>
                      openLink(calendarUrl(event, ref.read(webUrlProvider))),
                  child: const Text('Al calendario'),
                )
              : null,
        ),
        if (placeName != null || routable)
          ListTile(
            leading: const Icon(Icons.place),
            title: Text(placeName ?? 'Ubicación en el mapa'),
            trailing: routable
                ? TextButton(
                    // The platform the app runs on, also in a browser.
                    onPressed: () =>
                        openLink(directionsUrl(place, defaultTargetPlatform)),
                    child: const Text('Cómo llegar'),
                  )
                : null,
          )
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
        ChatCard(eventId: event.id, members: members.value),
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
        // Nobody can join a cancelled event.
        if (!event.isCancelled) ...[_Invite(event), const Divider()],
        switch (members) {
          AsyncValue(:final value?) => _Members(
            eventId: event.id,
            members: value,
            cancelled: event.isCancelled,
          ),
          AsyncValue(hasError: true) => _LoadError(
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
  const _Members({
    required this.eventId,
    required this.members,
    required this.cancelled,
  });

  final String eventId;
  final List<EventMember> members;

  /// Then nobody is coming: only who was in it.
  final bool cancelled;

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
        if (mine != null && !cancelled) _MyAnswer(eventId: eventId, mine: mine),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: Semantics(
            header: true,
            child: Text(
              cancelled ? 'Miembros' : 'Quién viene',
              style: theme.textTheme.titleSmall?.copyWith(
                color: theme.colorScheme.primary,
              ),
            ),
          ),
        ),
        if (!cancelled)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(rsvpSummary(members)),
          ),
        for (final member in members)
          ListTile(
            leading: ProfileAvatar(profile: member.profile),
            title: Text(member.profile.displayName),
            subtitle: switch ([
              if (member.role == MemberRole.organizer) 'Organizador',
              if (!cancelled) _answerText(member.rsvp),
            ]) {
              [] => null,
              final lines => Text(lines.join(' · ')),
            },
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
