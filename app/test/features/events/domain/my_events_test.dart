import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/features/events/domain/event.dart';
import 'package:rumbo/features/events/domain/my_events.dart';

Event _event(
  String title, {
  DateTime? startsAt,
  Duration? length,
  bool cancelled = false,
}) => Event(
  id: title,
  organizerId: 'user-1',
  title: title,
  inviteCode: 'code-$title',
  startsAt: startsAt,
  endsAt: startsAt?.add(length ?? const Duration(hours: 2)),
  cancelledAt: cancelled ? DateTime.utc(2027) : null,
);

List<String> _titles(List<Event> events) => [for (final e in events) e.title];

void main() {
  final now = DateTime.utc(2027, 1, 15, 12);

  test('splits upcoming, undated and past events', () {
    final events = groupMyEvents([
      _event('past', startsAt: DateTime.utc(2027, 1, 1)),
      _event('undated'),
      _event('upcoming', startsAt: DateTime.utc(2027, 2, 1)),
    ], now);

    expect(_titles(events.upcoming), ['upcoming']);
    expect(_titles(events.undated), ['undated']);
    expect(_titles(events.past), ['past']);
  });

  test('an event that is happening now is still upcoming', () {
    final events = groupMyEvents([
      _event('now', startsAt: now.subtract(const Duration(hours: 1))),
    ], now);

    expect(_titles(events.upcoming), ['now']);
    expect(events.past, isEmpty);
  });

  test('cancelled events are apart until their date goes by', () {
    final events = groupMyEvents([
      _event('undated', cancelled: true),
      _event('later', startsAt: DateTime.utc(2027, 3, 1), cancelled: true),
      _event('undated too', cancelled: true),
      _event('sooner', startsAt: DateTime.utc(2027, 2, 1), cancelled: true),
      _event('past', startsAt: DateTime.utc(2027, 1, 1), cancelled: true),
    ], now);

    expect(events.upcoming, isEmpty);
    expect(events.undated, isEmpty);
    expect(_titles(events.cancelled), [
      'sooner',
      'later',
      'undated',
      'undated too',
    ]);
    expect(_titles(events.past), ['past']);
  });

  test('upcoming events go soonest first and past ones latest first', () {
    final events = groupMyEvents([
      _event('in a month', startsAt: DateTime.utc(2027, 2, 15)),
      _event('a month ago', startsAt: DateTime.utc(2026, 12, 15)),
      _event('tomorrow', startsAt: DateTime.utc(2027, 1, 16)),
      _event('yesterday', startsAt: DateTime.utc(2027, 1, 14)),
    ], now);

    expect(_titles(events.upcoming), ['tomorrow', 'in a month']);
    expect(_titles(events.past), ['yesterday', 'a month ago']);
  });
}
