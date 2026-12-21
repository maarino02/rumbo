import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/features/chat/domain/chat_merge.dart';
import 'package:rumbo/features/chat/domain/messages_page.dart';

import '../../../helpers/fake_chat_repository.dart';

MessagesPage _page(List<int> ids, {int? from}) =>
    MessagesPage(messages: [for (final id in ids) testMessage(id)], from: from);

void main() {
  group('withMessageAdded', () {
    test('puts a new message first', () {
      expect(
        withMessageAdded(_page([5, 4], from: 4), testMessage(6)),
        _page([6, 5, 4], from: 4),
      );
      expect(withMessageAdded(_page([]), testMessage(1)), _page([1]));
    });

    test('puts a message that arrives late in its place', () {
      expect(
        withMessageAdded(_page([6, 4], from: 4), testMessage(5)),
        _page([6, 5, 4], from: 4),
      );
      expect(withMessageAdded(_page([6, 4]), testMessage(3)), _page([6, 4, 3]));
    });

    test('leaves out a message among the ones not loaded', () {
      final page = _page([6, 4], from: 4);

      expect(withMessageAdded(page, testMessage(3)), same(page));
    });

    test('changes nothing if the message is already there', () {
      final page = _page([6, 5, 4]);

      for (final id in [6, 5, 4]) {
        expect(withMessageAdded(page, testMessage(id)), same(page));
      }
    });
  });

  group('withMessageRemoved', () {
    test('removes the message and keeps where the page starts', () {
      expect(
        withMessageRemoved(_page([6, 5, 4], from: 4), 4),
        _page([6, 5], from: 4),
      );
    });

    test('changes nothing if the message is of another event', () {
      final page = _page([6, 5]);

      expect(withMessageRemoved(page, 99), same(page));
    });
  });

  group('withOlder', () {
    test('adds the older messages at the end', () {
      expect(
        withOlder(_page([6, 5], from: 5), _page([4, 3], from: 3)),
        _page([6, 5, 4, 3], from: 3),
      );
      expect(withOlder(_page([6, 5], from: 5), _page([4])), _page([6, 5, 4]));
    });

    test('does not repeat what is already there', () {
      expect(
        withOlder(_page([6, 5], from: 5), _page([6, 4, 3], from: 3)),
        _page([6, 5, 4, 3], from: 3),
      );
    });
  });
}
