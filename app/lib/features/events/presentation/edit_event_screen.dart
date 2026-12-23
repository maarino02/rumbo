import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/features/auth/presentation/auth_state_provider.dart';
import 'package:rumbo/features/events/domain/event.dart';
import 'package:rumbo/features/events/domain/event_failure.dart';
import 'package:rumbo/features/events/presentation/event_form_screen.dart';
import 'package:rumbo/features/events/presentation/event_providers.dart';
import 'package:rumbo/features/polls/domain/poll_kind.dart';
import 'package:rumbo/features/polls/presentation/poll_providers.dart';

/// The form to edit an event, loaded by id: the route can be opened from a
/// URL, without the event in memory. Its polls are loaded too, to lock what
/// an open one is deciding.
class EditEventScreen extends ConsumerWidget {
  const EditEventScreen({required this.eventId, super.key});

  final String eventId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final event = ref.watch(eventProvider(eventId));
    final polls = ref.watch(eventPollsProvider(eventId));
    final userId = ref.watch(currentUserProvider)?.id;
    return switch (event) {
      AsyncValue(value: Event(isCancelled: true)) => const _Message(
        child: Text(
          'Esta quedada está cancelada y ya no se puede editar.',
          textAlign: TextAlign.center,
        ),
      ),
      // The form waits for the polls: without them it could offer a change
      // the database would reject.
      AsyncValue(value: final event?) when event.organizerId == userId =>
        switch (polls) {
          AsyncValue(value: final polls?) => EventFormScreen(
            event: event,
            datesLocked: isDeciding(polls, PollKind.date),
            placeLocked: isDeciding(polls, PollKind.place),
          ),
          AsyncValue(hasError: true) => _LoadError(
            onRetry: () => ref.invalidate(eventPollsProvider(eventId)),
          ),
          _ => const _Loading(),
        },
      // Not the organizer, or an event the user cannot see: the database
      // would reject the changes anyway, so the form is not shown.
      AsyncValue(hasValue: true) ||
      AsyncValue(error: EventFailure.notFound) => const _Message(
        child: Text(
          'Solo quien organiza la quedada puede editarla.',
          textAlign: TextAlign.center,
        ),
      ),
      AsyncValue(hasError: true) => _LoadError(
        onRetry: () => ref.invalidate(eventProvider(eventId)),
      ),
      _ => const _Loading(),
    };
  }
}

/// The form to create an event that repeats another one (ADR-0010), loaded
/// by id like [EditEventScreen]. Here because it shows the same messages.
class RepeatEventScreen extends ConsumerWidget {
  const RepeatEventScreen({required this.eventId, super.key});

  final String eventId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final event = ref.watch(eventProvider(eventId));
    final userId = ref.watch(currentUserProvider)?.id;
    return switch (event) {
      // Also a cancelled or past event: it is the next one that matters.
      AsyncValue(value: final event?) when event.organizerId == userId =>
        EventFormScreen(repeatOf: event),
      // The database would reject it: only its organizer tells its members.
      AsyncValue(hasValue: true) ||
      AsyncValue(error: EventFailure.notFound) => const _Message(
        child: Text(
          'Solo quien organiza la quedada puede repetirla.',
          textAlign: TextAlign.center,
        ),
      ),
      AsyncValue(hasError: true) => _LoadError(
        onRetry: () => ref.invalidate(eventProvider(eventId)),
      ),
      _ => const _Loading(),
    };
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(),
    body: Center(
      child: Padding(padding: const EdgeInsets.all(32), child: child),
    ),
  );
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => _Message(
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

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(),
    body: const Center(child: CircularProgressIndicator()),
  );
}
