import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/app/retry.dart';
import 'package:rumbo/features/chat/domain/chat_failure.dart';
import 'package:rumbo/features/events/domain/event_failure.dart';
import 'package:rumbo/features/locations/domain/location_failure.dart';
import 'package:rumbo/features/notifications/domain/notifications_failure.dart';
import 'package:rumbo/features/polls/domain/poll_failure.dart';
import 'package:rumbo/features/profile/domain/profile_failure.dart';

void main() {
  test('only network failures load again', () {
    final failures = [
      ...EventFailure.values,
      ...PollFailure.values,
      ...LocationFailure.values,
      ...ChatFailure.values,
      ...ProfileFailure.values,
      ...NotificationsFailure.values,
    ];

    expect(
      failures.where((failure) => retryNetworkFailures(0, failure) != null),
      [
        EventFailure.network,
        PollFailure.network,
        LocationFailure.network,
        ChatFailure.network,
        ProfileFailure.network,
        NotificationsFailure.network,
      ],
    );
    expect(retryNetworkFailures(0, Exception('other')), isNull);
  });

  test('waits longer each time, and gives up', () {
    Duration? wait(int count) =>
        retryNetworkFailures(count, EventFailure.network);

    expect(wait(0), const Duration(milliseconds: 200));
    expect(wait(1), const Duration(milliseconds: 400));
    expect(wait(10), isNull);
  });
}
