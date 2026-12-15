import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/app/router.dart';
import 'package:rumbo/app/routes.dart';
import 'package:rumbo/features/events/presentation/event_providers.dart';
import 'package:rumbo/features/locations/domain/location_failure.dart';
import 'package:rumbo/features/locations/domain/sharing_state.dart';
import 'package:rumbo/features/locations/presentation/location_texts.dart';
import 'package:rumbo/features/locations/presentation/sharing_notifier.dart';

/// Puts a strip above every screen while the location is being shared, so
/// that nobody forgets it: sharing goes on when they leave the event.
class SharingBanner extends ConsumerWidget {
  const SharingBanner({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(sharingProvider, (previous, next) {
      // If it could not start, the card where the user tapped says why.
      if (previous is SharingOn && previous.phase != SharingPhase.starting) {
        if (next case SharingOff(:final reason?)) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(sharingStopMessage(reason))));
        }
      }
    });
    final sharing = ref.watch(sharingProvider);
    final on = sharing is SharingOn ? sharing : null;
    return Column(
      children: [
        if (on != null) _Strip(on.eventId),
        Expanded(
          // The strip already leaves room for the status bar.
          child: MediaQuery.removePadding(
            context: context,
            removeTop: on != null,
            // Each screen hides from screen readers what was drawn before it
            // (the screens below). Its own container keeps the strip out of
            // that.
            child: Semantics(container: true, child: child),
          ),
        ),
      ],
    );
  }
}

class _Strip extends ConsumerWidget {
  const _Strip(this.eventId);

  final String eventId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = Theme.of(context).colorScheme;
    final title = ref.watch(eventProvider(eventId)).value?.title;
    return Material(
      color: colors.primaryContainer,
      child: SafeArea(
        bottom: false,
        child: Row(
          children: [
            Expanded(
              child: InkWell(
                // The strip is outside the navigator of the app, so there is
                // no `context.go` here.
                onTap: () =>
                    ref.read(routerProvider).go(AppRoutes.event(eventId)),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      Icon(
                        Icons.my_location,
                        size: 18,
                        color: colors.onPrimaryContainer,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          title == null
                              ? 'Compartiendo tu ubicación'
                              : 'Compartiendo tu ubicación en $title',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: colors.onPrimaryContainer),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: colors.onPrimaryContainer,
              ),
              onPressed: () => unawaited(_stop(context, ref)),
              child: const Text('Parar'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _stop(BuildContext context, WidgetRef ref) async {
    // Taken before: the strip goes away as soon as sharing stops.
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(sharingProvider.notifier).stop(eventId);
    } on LocationFailure catch (failure) {
      messenger.showSnackBar(
        SnackBar(content: Text(locationFailureMessage(failure))),
      );
    }
  }
}
