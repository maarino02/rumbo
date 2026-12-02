import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/features/events/presentation/event_validators.dart';

void main() {
  group('title', () {
    test('is required', () {
      expect(validateTitle(''), 'Ponle un título');
      expect(validateTitle('   '), 'Ponle un título');
      expect(validateTitle(null), 'Ponle un título');
    });

    test('allows up to 100 characters, counted like the database', () {
      expect(validateTitle('a' * 100), isNull);
      expect(validateTitle('a' * 101), 'Usa como máximo 100 caracteres');
      // An emoji is one character for char_length but two UTF-16 units.
      expect(validateTitle('🎉' * 100), isNull);
    });

    test('ignores the spaces at either end, which are not saved', () {
      expect(validateTitle('  ${'a' * 100}  '), isNull);
    });
  });

  test('description and place are optional but bounded', () {
    expect(validateDescription(''), isNull);
    expect(validateDescription('a' * 1000), isNull);
    expect(validateDescription('a' * 1001), 'Usa como máximo 1000 caracteres');
    expect(validatePlaceName(null), isNull);
    expect(validatePlaceName('a' * 200), isNull);
    expect(validatePlaceName('a' * 201), 'Usa como máximo 200 caracteres');
  });

  group('dates', () {
    final now = DateTime(2027, 1, 15, 12);

    test('a new event needs a start in the future', () {
      expect(
        validateEventStart(null, now, isNew: true),
        'Elige cuándo empieza',
      );
      expect(
        validateEventStart(DateTime(2027, 1, 15, 11), now, isNew: true),
        'Esa fecha ya ha pasado',
      );
      expect(
        validateEventStart(DateTime(2027, 1, 15, 13), now, isNew: true),
        isNull,
      );
    });

    test('an existing event can keep a start in the past', () {
      expect(
        validateEventStart(null, now, isNew: false),
        'Elige cuándo empieza',
      );
      expect(
        validateEventStart(DateTime(2027, 1, 15, 11), now, isNew: false),
        isNull,
      );
    });

    test('an event ends after it starts', () {
      final start = DateTime(2027, 1, 15, 20);

      expect(validateEventEnd(start, DateTime(2027, 1, 15, 22)), isNull);
      expect(
        validateEventEnd(start, start),
        'Tiene que terminar después de empezar',
      );
      expect(
        validateEventEnd(start, DateTime(2027, 1, 15, 19)),
        'Tiene que terminar después de empezar',
      );
    });
  });
}
