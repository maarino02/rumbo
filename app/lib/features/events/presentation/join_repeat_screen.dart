import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/app/routes.dart';
import 'package:rumbo/features/events/data/events_repository.dart';
import 'package:rumbo/features/events/domain/event_failure.dart';
import 'package:rumbo/features/events/presentation/event_failure_message.dart';

/// The invitation code of a repetition, for a member of the event it repeats.
/// `autoDispose`: asked again each time, since it may have been cancelled.
final repeatInviteCodeProvider = FutureProvider.autoDispose
    .family<String?, String>(
      (ref, eventId) =>
          ref.watch(eventsRepositoryProvider).repeatInviteCode(eventId),
    );

/// Where the notification of a repetition leads (ADR-0010): it asks for the
/// invitation of the new event and opens it, so that the user sees what it is
/// and decides whether to join.
class JoinRepeatScreen extends ConsumerWidget {
  const JoinRepeatScreen({required this.eventId, super.key});

  /// The new event, which the user cannot see yet.
  final String eventId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = repeatInviteCodeProvider(eventId);
    // Navigating is not drawing: it goes in a listener, not in the build.
    ref.listen(provider, (_, next) {
      if (next case AsyncData(value: final code?)) {
        context.go(AppRoutes.inviteWithCode(code));
      }
    });
    return Scaffold(
      appBar: AppBar(),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: switch (ref.watch(provider)) {
            AsyncValue(hasValue: true, value: null) => const Text(
              'Esta quedada ya no está disponible. Puede que la hayan '
              'cancelado.',
              textAlign: TextAlign.center,
            ),
            AsyncValue(:final EventFailure error) => Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(eventFailureMessage(error), textAlign: TextAlign.center),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () => ref.invalidate(provider),
                  child: const Text('Reintentar'),
                ),
              ],
            ),
            // Also while it goes to the invitation.
            _ => const CircularProgressIndicator(),
          },
        ),
      ),
    );
  }
}
