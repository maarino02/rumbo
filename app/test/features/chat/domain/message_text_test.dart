import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/features/chat/domain/message_text.dart';

void main() {
  test('the spaces around a message are not sent, the ones inside are', () {
    expect(messageBody('  Llego\n\ntarde \n'), 'Llego\n\ntarde');
  });

  test('a blank message is not valid', () {
    expect(messageBody(''), isNull);
    expect(messageBody(' \n\t '), isNull);
  });

  test('the limit does not count the spaces around the message', () {
    expect(messageBody('  ${'a' * 1000}  '), 'a' * 1000);
    expect(messageBody('a' * 1001), isNull);
  });

  test('an emoji counts as one character, as in the database', () {
    expect('👍'.length, 2);
    expect(messageLength('👍'), 1);
    expect(messageBody('👍' * 1000), '👍' * 1000);
    expect(messageBody('👍' * 1001), isNull);
  });
}
