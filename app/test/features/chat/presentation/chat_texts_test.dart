import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:rumbo/features/chat/presentation/chat_texts.dart';

void main() {
  setUpAll(() => initializeDateFormatting('es'));

  test('today, yesterday and before that', () {
    final now = DateTime(2027, 3, 1, 0, 5);

    expect(formatChatDay(DateTime(2027, 3, 1, 0, 1), now), 'Hoy');
    // Four minutes ago, but of the day before, and of another month.
    expect(formatChatDay(DateTime(2027, 2, 28, 23, 59), now), 'Ayer');
    expect(formatChatDay(DateTime(2027, 2, 27, 12), now), 'sáb, 27 feb');
    expect(formatChatDay(DateTime(2026, 12, 31), now), 'jue, 31 dic 2026');
  });

  test('while the members load, nobody is said to have left', () {
    expect(authorName('user-2', null), '…');
    expect(authorName('user-2', []), 'Alguien que ya no está');
  });
}
