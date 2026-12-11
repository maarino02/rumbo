import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/features/places/domain/place.dart';
import 'package:rumbo/features/polls/presentation/poll_validators.dart';

void main() {
  test('a poll needs at least 2 options', () {
    expect(validateOptionCount(0), isNotNull);
    expect(validateOptionCount(1), 'Añade al menos 2 opciones');
    expect(validateOptionCount(2), isNull);
    expect(validateOptionCount(maxPollOptions), isNull);
  });

  test('a poll closes in the future', () {
    final now = DateTime(2099, 1, 1, 12);

    expect(
      validatePollClosing(now.add(const Duration(minutes: 1)), now),
      isNull,
    );
    expect(validatePollClosing(now, now), 'Tiene que cerrar en el futuro');
  });

  group('validateDateOption', () {
    final closesAt = DateTime(2099, 1, 3, 12);

    test('a date after the closing time is valid', () {
      expect(
        validateDateOption(
          DateTime(2099, 1, 4, 20),
          DateTime(2099, 1, 4, 22),
          closesAt,
        ),
        isNull,
      );
    });

    test('it must end after it starts', () {
      final start = DateTime(2099, 1, 4, 20);

      expect(
        validateDateOption(start, start, closesAt),
        'Tiene que terminar después de empezar',
      );
    });

    test('it must start after the poll closes, not at the same time', () {
      expect(
        validateDateOption(
          closesAt,
          closesAt.add(const Duration(hours: 2)),
          closesAt,
        ),
        'Tiene que empezar después de que cierre la votación',
      );
      expect(
        validateDateOption(
          closesAt.add(const Duration(minutes: 1)),
          closesAt.add(const Duration(hours: 2)),
          closesAt,
        ),
        isNull,
      );
    });
  });

  group('duplicateOptionErrors', () {
    test('marks every repeat but the first', () {
      expect(duplicateOptionErrors(['a', 'b', 'a', 'a']), [
        null,
        null,
        'Esta opción está repetida',
        'Esta opción está repetida',
      ]);
    });

    test('compares dates and places by value', () {
      final date = (
        startsAt: DateTime(2099, 1, 4, 20),
        endsAt: DateTime(2099, 1, 4, 22),
      );
      final sameDate = (
        startsAt: DateTime(2099, 1, 4, 20),
        endsAt: DateTime(2099, 1, 4, 22),
      );
      final longer = (
        startsAt: DateTime(2099, 1, 4, 20),
        endsAt: DateTime(2099, 1, 4, 23),
      );

      expect(duplicateOptionErrors([date, sameDate, longer]), [
        null,
        isNotNull,
        null,
      ]);
      expect(
        duplicateOptionErrors(const [Place(name: 'Bar'), Place(name: 'Bar')]),
        [null, isNotNull],
      );
    });
  });
}
