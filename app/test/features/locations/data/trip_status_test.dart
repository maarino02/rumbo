import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/features/locations/data/device_location.dart';
import 'package:rumbo/features/locations/data/trip_status.dart';
import 'package:rumbo/features/locations/domain/trip_content.dart';

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const channel = ChannelTripStatus.channel;
  const status = ChannelTripStatus();
  final content = TripContent(
    title: 'Cena',
    text: 'De camino',
    shortText: '20:45',
    updatedAt: DateTime.fromMillisecondsSinceEpoch(1800000000000),
    link: Uri.parse('rumbo://app/events/event-1/live'),
  );

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('sends the names that the native code reads', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
    await status.start(content);
    await status.update(content);
    await status.end();

    const arguments = {
      'title': 'Cena',
      'text': 'De camino',
      'shortText': '20:45',
      'updatedAt': 1800000000000,
      'link': 'rumbo://app/events/event-1/live',
    };
    expect(calls, [
      isMethodCall('start', arguments: arguments),
      isMethodCall('update', arguments: arguments),
      isMethodCall('end', arguments: null),
    ]);
  });

  test('never fails', () async {
    // Without a handler: there is no native code.
    await status.start(content);

    messenger.setMockMethodCallHandler(
      channel,
      (_) => throw PlatformException(code: 'broken'),
    );
    await status.update(content);
    await status.end();
  });

  test('only shows the trip where it goes on outside the app', () {
    TripStatus status({required bool inBackground}) {
      final container = ProviderContainer(
        overrides: [
          canShareInBackgroundProvider.overrideWithValue(inBackground),
        ],
      );
      addTearDown(container.dispose);
      return container.read(tripStatusProvider);
    }

    expect(status(inBackground: true), isA<ChannelTripStatus>());
    expect(status(inBackground: false), isA<NoTripStatus>());
  });
}
