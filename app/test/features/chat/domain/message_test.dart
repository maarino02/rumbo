import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/features/chat/domain/message.dart';

void main() {
  const row = <String, dynamic>{
    'id': 7,
    'user_id': 'user-2',
    'body': 'Llego tarde',
    'created_at': '2027-01-15T19:00:00+00:00',
  };

  test('reads a row', () {
    expect(
      Message.fromJson(row),
      Message(
        id: 7,
        userId: 'user-2',
        body: 'Llego tarde',
        createdAt: DateTime.utc(2027, 1, 15, 19),
      ),
    );
  });

  test('a row it cannot read is a FormatException without the text', () {
    for (final wrong in [
      {...row, 'id': '7'},
      {...row}..remove('user_id'),
      {...row, 'created_at': 'ayer'},
    ]) {
      expect(
        () => Message.fromJson(wrong),
        throwsA(
          isA<FormatException>().having(
            (e) => '$e',
            'message',
            isNot(contains('Llego tarde')),
          ),
        ),
      );
    }
  });

  test('its description leaves the text out', () {
    expect('${Message.fromJson(row)}', isNot(contains('Llego tarde')));
  });
}
