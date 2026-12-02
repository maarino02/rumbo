import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/features/events/presentation/invitation.dart';

import '../../../helpers/fake_events_repository.dart';

void main() {
  test('the link is the invite page of the web app with the code', () {
    expect(
      inviteLink('https://maarino02.github.io/rumbo', 'Ab-_12'),
      'https://maarino02.github.io/rumbo/invite/?code=Ab-_12',
    );
  });

  test('the code is encoded, whatever it contains', () {
    expect(
      inviteLink('http://localhost:3000', 'a b&c'),
      'http://localhost:3000/invite/?code=a+b%26c',
    );
  });

  test('the message tells what the invitation is about', () {
    expect(
      inviteMessage('https://rumbo.test', testEvent(title: 'Cena')),
      'Te invito a «Cena» en Rumbo: '
      'https://rumbo.test/invite/?code=code-event-1',
    );
  });
}
