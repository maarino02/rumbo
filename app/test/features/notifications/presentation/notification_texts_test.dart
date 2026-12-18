import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/features/notifications/domain/unseen_notification.dart';
import 'package:rumbo/features/notifications/presentation/notification_texts.dart';
import 'package:rumbo/features/polls/domain/poll_kind.dart';

UnseenNotification _of(
  NotificationKind kind, {
  PollKind? pollKind,
  bool closed = false,
  bool hasWinner = false,
  String? actorName,
}) => UnseenNotification(
  id: 'n-1',
  eventId: 'event-1',
  eventTitle: 'Cena',
  kind: kind,
  createdAt: DateTime.utc(2027),
  pollKind: pollKind,
  pollClosed: closed,
  hasWinner: hasWinner,
  actorName: actorName,
);

void main() {
  test('the same texts as the push', () {
    // supabase/functions/send-notifications/messages.ts
    expect(
      notificationText(_of(NotificationKind.memberJoined, actorName: 'Luis')),
      'Luis se ha unido',
    );
    expect(
      notificationText(
        _of(NotificationKind.pollOpened, pollKind: PollKind.date),
      ),
      'Vota la fecha',
    );
    expect(
      notificationText(
        _of(NotificationKind.pollOpened, pollKind: PollKind.place),
      ),
      'Vota el sitio',
    );
    expect(
      notificationText(
        _of(
          NotificationKind.pollClosed,
          pollKind: PollKind.place,
          hasWinner: true,
        ),
      ),
      'Ya hay sitio',
    );
    expect(
      notificationText(
        _of(NotificationKind.pollClosed, pollKind: PollKind.date),
      ),
      'La votación de la fecha ha terminado sin votos',
    );
  });

  test('only an open poll that is already closed is outdated', () {
    expect(_of(NotificationKind.pollOpened, closed: true).isOutdated, isTrue);
    expect(_of(NotificationKind.pollOpened).isOutdated, isFalse);
    expect(_of(NotificationKind.pollClosed, closed: true).isOutdated, isFalse);
  });
}
