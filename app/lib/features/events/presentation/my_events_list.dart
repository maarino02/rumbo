import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/app/routes.dart';
import 'package:rumbo/features/auth/presentation/auth_state_provider.dart';
import 'package:rumbo/features/chat/domain/chat_unread.dart';
import 'package:rumbo/features/chat/presentation/chat_unread_badge.dart';
import 'package:rumbo/features/chat/presentation/chat_unread_provider.dart';
import 'package:rumbo/features/events/domain/event.dart';
import 'package:rumbo/features/events/domain/my_events.dart';
import 'package:rumbo/features/events/presentation/event_dates.dart';
import 'package:rumbo/features/events/presentation/my_events_provider.dart';

/// The user's events in three sections: upcoming, without a date and past.
/// Pull down to fetch them again.
class MyEventsList extends ConsumerWidget {
  const MyEventsList({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final events = ref.watch(myEventsProvider);
    // While refreshing, the AsyncValue keeps the previous list (and has
    // `isLoading` true), so the list stays on screen under the indicator.
    return switch (events) {
      AsyncValue(:final value?) => RefreshIndicator(
        // ref.refresh invalidates the provider and returns its new future;
        // the indicator spins until that future and the unread messages are
        // loaded. `.wait` waits for both, like `Promise.all` in JavaScript.
        onRefresh: () => (
          ref.refresh(myEventsProvider.future),
          ref.read(chatUnreadProvider.notifier).reload(),
        ).wait,
        child: value.isEmpty
            ? const _NoEvents()
            : _Sections(groupMyEvents(value, DateTime.now())),
      ),
      AsyncValue(hasError: true) => _LoadError(
        onRetry: () => ref.invalidate(myEventsProvider),
      ),
      _ => const Center(child: CircularProgressIndicator()),
    };
  }
}

class _Sections extends ConsumerWidget {
  const _Sections(this.events);

  final MyEvents events;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userId = ref.watch(currentUserProvider)?.id;
    final now = DateTime.now();
    // One list for all the sections, so they scroll together. Empty
    // sections are left out, header included.
    return ListView(
      children: [
        for (final (title, list) in [
          ('Próximas', events.upcoming),
          ('Canceladas', events.cancelled),
          ('Fecha por decidir', events.undated),
          ('Pasadas', events.past),
        ])
          if (list.isNotEmpty) ...[
            _SectionHeader(title),
            for (final event in list)
              _EventTile(
                event: event,
                isOrganizer: event.organizerId == userId,
                now: now,
              ),
          ],
      ],
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      // Read as a heading by screen readers.
      child: Semantics(
        header: true,
        child: Text(
          title,
          style: theme.textTheme.titleSmall?.copyWith(
            color: theme.colorScheme.primary,
          ),
        ),
      ),
    );
  }
}

class _EventTile extends ConsumerWidget {
  const _EventTile({
    required this.event,
    required this.isOrganizer,
    required this.now,
  });

  final Event event;
  final bool isOrganizer;
  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final placeName = event.place?.name;
    // `select`: this tile only builds again when its own chat changes.
    final chat = ref.watch(
      chatUnreadProvider.select(
        (counts) => counts.value?[event.id] ?? ChatUnread.none,
      ),
    );
    final label = event.isCancelled
        ? Text(
            'Cancelada',
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.error,
            ),
          )
        : isOrganizer
        ? Text(
            'Organizas tú',
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.primary,
            ),
          )
        : null;
    return ListTile(
      title: Text(event.title),
      subtitle: Text(
        [
          formatEventDates(
            event.startsAt,
            event.endsAt,
            now,
            openEnded: event.openEnded,
          ),
          ?placeName,
        ].join('\n'),
      ),
      isThreeLine: placeName != null,
      onTap: () => context.go(AppRoutes.event(event.id)),
      trailing: chat.unread == 0
          ? label
          : Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 16,
              children: [
                ?label,
                ChatUnreadBadge(chat: chat),
              ],
            ),
    );
  }
}

class _NoEvents extends StatelessWidget {
  const _NoEvents();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // A ListView, not a Column: pull to refresh needs something scrollable,
    // even when there is nothing to scroll.
    return ListView(
      padding: const EdgeInsets.all(32),
      children: [
        const SizedBox(height: 48),
        Text(
          'Aún no tienes quedadas',
          style: theme.textTheme.titleMedium,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 8),
        const Text(
          'Crea una o únete con el enlace que te pase un amigo.',
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('No hemos podido cargar tus quedadas.'),
          const SizedBox(height: 16),
          FilledButton(onPressed: onRetry, child: const Text('Reintentar')),
        ],
      ),
    );
  }
}
