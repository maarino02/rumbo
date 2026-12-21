import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rumbo/features/chat/domain/chat_failure.dart';
import 'package:rumbo/features/events/domain/event_failure.dart';
import 'package:rumbo/features/locations/domain/location_failure.dart';
import 'package:rumbo/features/notifications/domain/notifications_failure.dart';
import 'package:rumbo/features/polls/domain/poll_failure.dart';
import 'package:rumbo/features/profile/domain/profile_failure.dart';

/// When a provider that failed to load loads again on its own, or `null` if
/// it does not.
///
/// Only when the server could not be reached: the connection may come back at
/// any time. An event that does not exist will not appear by asking again,
/// and each attempt opens its real-time channel again.
///
/// While it tries, the state is an `AsyncLoading` that carries the error, not
/// an `AsyncError`. To show the error meanwhile, match on
/// `AsyncValue(hasError: true)`.
Duration? retryNetworkFailures(int retryCount, Object error) => switch (error) {
  EventFailure.network ||
  PollFailure.network ||
  LocationFailure.network ||
  ChatFailure.network ||
  ProfileFailure.network ||
  NotificationsFailure.network => ProviderContainer.defaultRetry(
    retryCount,
    error,
  ),
  _ => null,
};
