import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/app/routes.dart';
import 'package:rumbo/core/presentation/widgets/form_error_message.dart';
import 'package:rumbo/features/auth/presentation/auth_state_provider.dart';
import 'package:rumbo/features/events/domain/event.dart';
import 'package:rumbo/features/events/domain/event_failure.dart';
import 'package:rumbo/features/events/domain/event_member.dart';
import 'package:rumbo/features/events/domain/member_role.dart';
import 'package:rumbo/features/events/domain/rsvp.dart';
import 'package:rumbo/features/events/presentation/event_dates.dart';
import 'package:rumbo/features/events/presentation/event_failure_message.dart';
import 'package:rumbo/features/events/presentation/event_providers.dart';
import 'package:rumbo/features/profile/presentation/widgets/profile_avatar.dart';

/// One event: its data, the user's answer and who is coming.
class EventDetailScreen extends ConsumerWidget {
  const EventDetailScreen({required this.eventId, super.key});

  final String eventId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final event = ref.watch(eventProvider(eventId));
    return Scaffold(
      appBar: AppBar(title: Text(event.value?.title ?? '')),
      body: SafeArea(
        child: switch (event) {
          AsyncValue(:final value?) => RefreshIndicator(
            // Both requests at once; the indicator spins until both end.
            onRefresh: () => Future.wait([
              ref.refresh(eventProvider(eventId).future),
              ref.refresh(eventMembersProvider(eventId).future),
            ]),
            child: _EventContent(value),
          ),
          // Deleted, removed from it or never existed: RLS does not tell
          // these apart, and neither does the screen.
          AsyncError(error: EventFailure.notFound) => const _NotFound(),
          AsyncError() => _LoadError(
            onRetry: () => ref.invalidate(eventProvider(eventId)),
          ),
          _ => const Center(child: CircularProgressIndicator()),
        },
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
    final placeName = event.place?.name;
    final description = event.description;
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 8),
      children: [
        ListTile(
          leading: const Icon(Icons.event),
          title: Text(
            formatEventDates(event.startsAt, event.endsAt, DateTime.now()),
          ),
        ),
        if (placeName != null)
          ListTile(leading: const Icon(Icons.place), title: Text(placeName)),
        if (description != null)
          ListTile(leading: const Icon(Icons.notes), title: Text(description)),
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
