import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/features/auth/presentation/auth_state_provider.dart';
import 'package:rumbo/features/events/domain/event_failure.dart';
import 'package:rumbo/features/events/presentation/event_form_screen.dart';
import 'package:rumbo/features/events/presentation/event_providers.dart';

/// The form to edit an event, loaded by id: the route can be opened from a
/// URL, without the event in memory.
class EditEventScreen extends ConsumerWidget {
  const EditEventScreen({required this.eventId, super.key});

  final String eventId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final event = ref.watch(eventProvider(eventId));
    final userId = ref.watch(currentUserProvider)?.id;
    return switch (event) {
      AsyncValue(:final value?) when value.organizerId == userId =>
        EventFormScreen(event: value),
      // Not the organizer, or an event the user cannot see: the database
      // would reject the changes anyway, so the form is not shown.
      AsyncValue(hasValue: true) ||
      AsyncError(error: EventFailure.notFound) => const _Message(
        child: Text(
          'Solo quien organiza la quedada puede editarla.',
          textAlign: TextAlign.center,
        ),
      ),
      AsyncError() => _Message(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('No hemos podido cargar la quedada.'),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => ref.invalidate(eventProvider(eventId)),
              child: const Text('Reintentar'),
            ),
          ],
        ),
      ),
      _ => Scaffold(
        appBar: AppBar(),
        body: const Center(child: CircularProgressIndicator()),
      ),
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
