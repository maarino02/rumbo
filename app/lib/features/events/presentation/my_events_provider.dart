import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rumbo/features/auth/presentation/auth_state_provider.dart';
import 'package:rumbo/features/events/data/events_repository.dart';
import 'package:rumbo/features/events/domain/event.dart';

/// The events of the signed-in user, as the database returns them.
///
/// A FutureProvider runs its function once and keeps the result until it is
/// invalidated or one of the providers it watches changes.
final myEventsProvider = FutureProvider<List<Event>>((ref) async {
  // Watching the user fetches the list again on every sign-in and sign-out,
  // so the events of the previous user are never shown to the next one.
  final user = ref.watch(currentUserProvider);
  if (user == null) return const [];
  return ref.watch(eventsRepositoryProvider).fetchMyEvents();
});
