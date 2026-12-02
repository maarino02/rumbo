import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/features/events/presentation/open_in_app.dart';

void main() {
  test('offers the app only in the browser of a phone', () {
    for (final platform in TargetPlatform.values) {
      final phone =
          platform == TargetPlatform.android || platform == TargetPlatform.iOS;
      expect(
        canOpenInApp(isWeb: true, platform: platform),
        phone,
        reason: '$platform',
      );
      // Inside the app there is nothing to open.
      expect(canOpenInApp(isWeb: false, platform: platform), isFalse);
    }
  });

  test('the app link uses the custom scheme and keeps the code', () {
    expect(appInviteUri('Ab-_12').toString(), 'rumbo://app/invite?code=Ab-_12');
  });
}
