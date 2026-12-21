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
  bool dateChanged = false,
  bool placeChanged = false,
  DateTime? eventStartsAt,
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
  dateChanged: dateChanged,
  placeChanged: placeChanged,
  eventStartsAt: eventStartsAt,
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
    expect(
      notificationText(_of(NotificationKind.eventChanged, dateChanged: true)),
      'Ha cambiado la fecha o la hora',
    );
    expect(
      notificationText(_of(NotificationKind.eventChanged, placeChanged: true)),
      'Ha cambiado el sitio',
    );
    expect(
      notificationText(
        _of(
          NotificationKind.eventChanged,
          dateChanged: true,
          placeChanged: true,
        ),
      ),
      'Han cambiado la fecha y el sitio',
    );
    expect(
      notificationText(_of(NotificationKind.eventCancelled)),
      'Se ha cancelado',
    );
    expect(
      notificationText(_of(NotificationKind.eventReminder)),
      'Empieza pronto. Ya puedes compartir tu ubicación',
    );
  });

  test('what no longer helps is outdated', () {
    final now = DateTime.utc(2027, 1, 15, 20);
    bool outdated(UnseenNotification n) => n.isOutdatedAt(now);

    expect(outdated(_of(NotificationKind.pollOpened)), isFalse);
    expect(outdated(_of(NotificationKind.pollOpened, closed: true)), isTrue);
    expect(outdated(_of(NotificationKind.pollClosed, closed: true)), isFalse);
    expect(outdated(_of(NotificationKind.eventCancelled)), isFalse);
    expect(
      outdated(
        _of(
          NotificationKind.eventReminder,
          eventStartsAt: now.add(const Duration(minutes: 1)),
        ),
      ),
      isFalse,
    );
    expect(
      outdated(_of(NotificationKind.eventReminder, eventStartsAt: now)),
      isTrue,
    );
  });
}
