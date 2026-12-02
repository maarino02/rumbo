import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/features/auth/domain/auth_failure.dart';
import 'package:rumbo/features/auth/presentation/auth_failure_message.dart';

void main() {
  test('every failure has its own message', () {
    final messages = AuthFailure.values.map(authFailureMessage).toList();

    expect(messages, everyElement(isNotEmpty));
    // No two failures share a text, so none was copied by mistake.
    expect(messages.toSet(), hasLength(AuthFailure.values.length));
  });
}
