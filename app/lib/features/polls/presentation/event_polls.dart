import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/core/clock_provider.dart';
import 'package:rumbo/core/presentation/widgets/confirm_dialog.dart';
import 'package:rumbo/features/auth/presentation/auth_state_provider.dart';
import 'package:rumbo/features/events/presentation/event_dates.dart';
import 'package:rumbo/features/polls/domain/poll.dart';
import 'package:rumbo/features/polls/domain/poll_choice.dart';
import 'package:rumbo/features/polls/domain/poll_failure.dart';
import 'package:rumbo/features/polls/domain/poll_kind.dart';
import 'package:rumbo/features/polls/presentation/poll_failure_message.dart';
import 'package:rumbo/features/polls/presentation/poll_providers.dart';
import 'package:rumbo/features/profile/domain/profile.dart';
import 'package:rumbo/features/profile/presentation/widgets/profile_avatar.dart';

/// The polls of an event, open ones first: each with its options, their
/// votes and, once closed, the winner.
///
/// [profiles] are the members of the event by user id, to show who voted. A
/// voter is always a member: the database takes back the votes of whoever
/// leaves. The organizer ([organizerId]) can also close and delete polls.
class EventPolls extends ConsumerWidget {
  const EventPolls({
    required this.eventId,
    required this.organizerId,
    required this.profiles,
    super.key,
  });

  final String eventId;
  final String organizerId;
  final Map<String, Profile> profiles;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final polls = ref.watch(eventPollsProvider(eventId));
    final isOrganizer = ref.watch(currentUserProvider)?.id == organizerId;
    return switch (polls) {
      AsyncValue(:final value?) when value.isEmpty => const SizedBox.shrink(),
      AsyncValue(:final value?) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _SectionTitle('Votaciones'),
          // The closed ones stay below as a record of how the event was
          // decided. where keeps the order of the list (oldest first).
          for (final poll in [
            ...value.where((poll) => !poll.isClosed),
            ...value.where((poll) => poll.isClosed),
          ])
            _PollCard(poll: poll, profiles: profiles, isOrganizer: isOrganizer),
        ],
      ),
      AsyncValue(hasError: true) => ListTile(
        leading: const Icon(Icons.error_outline),
        title: const Text('No hemos podido cargar las votaciones.'),
        trailing: TextButton(
          onPressed: () => ref.invalidate(eventPollsProvider(eventId)),
          child: const Text('Reintentar'),
        ),
      ),
      // Loading: the section appears when there is something to show.
      _ => const SizedBox.shrink(),
    };
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Semantics(
        header: true,
        child: Text(
          text,
          style: theme.textTheme.titleSmall?.copyWith(
            color: theme.colorScheme.primary,
          ),
        ),
      ),
    );
  }
}

/// One poll. Stateful for two things: the options being saved, and a timer
/// that redraws the card when its closing time comes, so its options stop
/// taking votes even if the screen stays open.
class _PollCard extends ConsumerStatefulWidget {
  const _PollCard({
    required this.poll,
    required this.profiles,
    required this.isOrganizer,
  });

  final Poll poll;
  final Map<String, Profile> profiles;
  final bool isOrganizer;

  @override
  ConsumerState<_PollCard> createState() => _PollCardState();
}

class _PollCardState extends ConsumerState<_PollCard> {
  /// The options whose vote is being saved: only those are disabled.
  final _saving = <String>{};
  Timer? _closing;

  @override
  void initState() {
    super.initState();
    _scheduleClosing();
  }

  @override
  void didUpdateWidget(_PollCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.poll.closesAt != widget.poll.closesAt ||
        oldWidget.poll.isClosed != widget.poll.isClosed) {
      _scheduleClosing();
    }
  }

  @override
  void dispose() {
    _closing?.cancel();
    super.dispose();
  }

  void _scheduleClosing() {
    _closing?.cancel();
    final now = ref.read(clockProvider)();
    if (!widget.poll.isOpenAt(now)) return;
    // setState with nothing to change: build reads the clock again and finds
    // the poll no longer open.
    _closing = Timer(
      widget.poll.closesAt.difference(now),
      () => setState(() {}),
    );
  }

  Future<void> _toggle(PollOption option, {required bool vote}) async {
    final eventId = widget.poll.eventId;
    final notifier = ref.read(eventPollsProvider(eventId).notifier);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _saving.add(option.id));
    try {
      if (vote) {
        await notifier.vote(option.id);
      } else {
        await notifier.unvote(option.id);
      }
    } on PollFailure catch (failure) {
      messenger.showSnackBar(
        SnackBar(content: Text(pollFailureMessage(failure))),
      );
      // Closed under the user's feet: show how it ended.
      if (failure == PollFailure.closed) unawaited(notifier.reload());
    } finally {
      if (mounted) setState(() => _saving.remove(option.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final poll = widget.poll;
    final now = ref.watch(clockProvider)();
    final userId = ref.watch(currentUserProvider)?.id ?? '';
    final open = poll.isOpenAt(now);
    final theme = Theme.of(context);
    final status = poll.isClosed
        ? 'Cerrada'
        : open
        ? 'Cierra el ${formatEventDateTime(poll.closesAt, now)}'
        : 'Cerrando…';
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListTile(
              title: Text(
                poll.kind == PollKind.date
                    ? '¿Qué día quedamos?'
                    : '¿Dónde quedamos?',
                style: theme.textTheme.titleMedium,
              ),
              subtitle: Text(status),
              trailing: widget.isOrganizer ? _PollMenu(poll: poll) : null,
            ),
            for (final option in poll.options)
              if (poll.isClosed)
                _ClosedOption(
                  option: option,
                  won: option.id == poll.winningOptionId,
                  profiles: widget.profiles,
                  now: now,
                )
              else
                CheckboxListTile(
                  value: option.voteOf(userId) != null,
                  // null disables it: while saving, and once the time is up.
                  onChanged: !open || _saving.contains(option.id)
                      ? null
                      : (vote) => _toggle(option, vote: vote ?? false),
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(_choiceText(option.choice, now)),
                  subtitle: _Votes(option: option, profiles: widget.profiles),
                  secondary: _choiceIcon(option.choice),
                ),
            if (poll.isClosed && poll.winner == null)
              ListTile(
                title: Text(
                  poll.kind == PollKind.date
                      ? 'Nadie votó: la quedada sigue sin fecha.'
                      : 'Nadie votó: la quedada sigue sin sitio.',
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// An option of a closed poll: no checkbox, and the winner stands out.
class _ClosedOption extends StatelessWidget {
  const _ClosedOption({
    required this.option,
    required this.won,
    required this.profiles,
    required this.now,
  });

  final PollOption option;
  final bool won;
  final Map<String, Profile> profiles;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tile = ListTile(
      leading: won
          ? Icon(Icons.check_circle, color: theme.colorScheme.primary)
          : const Icon(Icons.radio_button_unchecked),
      title: Text(
        _choiceText(option.choice, now),
        style: won ? const TextStyle(fontWeight: FontWeight.bold) : null,
      ),
      subtitle: _Votes(option: option, profiles: profiles, won: won),
      trailing: _choiceIcon(option.choice),
    );
    // The options that lost are dimmed.
    return won ? tile : Opacity(opacity: 0.6, child: tile);
  }
}

/// "3 votos", with the photos of who voted: up to 5 and "+N" for the rest.
class _Votes extends StatelessWidget {
  const _Votes({
    required this.option,
    required this.profiles,
    this.won = false,
  });

  static const _maxPhotos = 5;

  final PollOption option;
  final Map<String, Profile> profiles;
  final bool won;

  @override
  Widget build(BuildContext context) {
    final count = option.votes.length;
    final voters = [for (final vote in option.votes) ?profiles[vote.userId]];
    final hidden = voters.length - _maxPhotos;
    // Wrap and not Row: on a narrow phone, what does not fit goes to the next
    // line instead of overflowing.
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      runSpacing: 4,
      children: [
        Text(
          [
            if (won) 'Ganadora',
            count == 1 ? '1 voto' : '$count votos',
          ].join(' · '),
        ),
        const SizedBox(width: 8),
        for (final profile in voters.take(_maxPhotos))
          Padding(
            padding: const EdgeInsets.only(right: 2),
            // The names are in the list of members; the photos here only
            // repeat them, so the screen reader skips them.
            child: ExcludeSemantics(
              child: ProfileAvatar(profile: profile, radius: 10),
            ),
          ),
        if (hidden > 0) Text('+$hidden'),
      ],
    );
  }
}

/// The text of an option: its dates, or the name of its place.
String _choiceText(PollChoice choice, DateTime now) => switch (choice) {
  DateChoice(:final startsAt, :final endsAt, :final openEnded) =>
    formatEventDates(startsAt, endsAt, now, openEnded: openEnded),
  PlaceChoice(:final place) => place.name ?? 'Punto en el mapa',
};

/// A pin for a place that has a point on the map.
Widget? _choiceIcon(PollChoice choice) => switch (choice) {
  PlaceChoice(:final place) when place.hasCoordinates => const Icon(
    Icons.place,
    semanticLabel: 'Con punto en el mapa',
  ),
  _ => null,
};

enum _PollAction { close, delete }

/// The ⋮ menu of a poll, for the organizer: close it now while it is not
/// closed, and delete it. Both ask first: neither can be undone.
class _PollMenu extends ConsumerWidget {
  const _PollMenu({required this.poll});

  final Poll poll;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return PopupMenuButton<_PollAction>(
      tooltip: 'Opciones de la votación',
      onSelected: (action) => switch (action) {
        _PollAction.close => _close(context, ref),
        _PollAction.delete => _delete(context, ref),
      },
      itemBuilder: (context) => [
        // Also when its time is up but the job has not closed it yet.
        if (!poll.isClosed)
          const PopupMenuItem(
            value: _PollAction.close,
            child: Text('Cerrar ahora'),
          ),
        const PopupMenuItem(
          value: _PollAction.delete,
          child: Text('Borrar votación'),
        ),
      ],
    );
  }

  bool get _isDate => poll.kind == PollKind.date;

  Future<void> _close(BuildContext context, WidgetRef ref) async {
    final confirmed = await confirmAction(
      context,
      title: '¿Cerrar la votación ahora?',
      message: _isDate
          ? 'Ganará la opción más votada y pasará a ser la fecha de la '
                'quedada.'
          : 'Ganará la opción más votada y pasará a ser el lugar de la '
                'quedada.',
      confirmLabel: 'Cerrar',
    );
    if (!confirmed || !context.mounted) return;
    await _run(
      context,
      ref,
      (notifier) => notifier.closeNow(poll.id),
      done: 'Votación cerrada',
    );
  }

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final confirmed = await confirmAction(
      context,
      title: '¿Borrar la votación?',
      message: [
        'Se perderán sus votos.',
        if (poll.isClosed)
          _isDate
              ? 'La quedada conserva la fecha elegida.'
              : 'La quedada conserva el lugar elegido.',
      ].join(' '),
      confirmLabel: 'Borrar',
    );
    if (!confirmed || !context.mounted) return;
    await _run(
      context,
      ref,
      (notifier) => notifier.deletePoll(poll.id),
      done: 'Votación borrada',
    );
  }

  /// Runs [action] and tells how it went. If the poll no longer exists
  /// (deleted by someone else meanwhile), the list is fetched again.
  Future<void> _run(
    BuildContext context,
    WidgetRef ref,
    Future<void> Function(EventPollsNotifier notifier) action, {
    required String done,
  }) async {
    // Taken before the await: the card may be gone after it.
    final messenger = ScaffoldMessenger.of(context);
    final provider = eventPollsProvider(poll.eventId);
    try {
      await action(ref.read(provider.notifier));
    } on PollFailure catch (failure) {
      messenger.showSnackBar(
        SnackBar(content: Text(pollFailureMessage(failure))),
      );
      // ref belongs to this widget: not usable once it is gone.
      if (failure == PollFailure.notFound && context.mounted) {
        unawaited(ref.read(provider.notifier).reload());
      }
      return;
    }
    messenger.showSnackBar(SnackBar(content: Text(done)));
  }
}
