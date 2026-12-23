import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/core/presentation/live_notifier.dart';

/// What the fake server reports. `add:x` can be applied; `ready` and
/// `reload` need a fetch; `gone` leaves nothing to show.
class _Server {
  final changes = StreamController<String>();

  /// One per fetch, so that each test decides when and how it ends.
  final fetches = <Completer<List<String>>>[];
}

class _ListNotifier extends LiveNotifier<List<String>, String> {
  _ListNotifier(this.server);

  final _Server server;

  @override
  Stream<String> watchChanges() => server.changes.stream;

  @override
  Future<List<String>> fetch() {
    final fetch = Completer<List<String>>();
    server.fetches.add(fetch);
    return fetch.future;
  }

  @override
  bool isSubscribed(String change) => change == 'ready';

  @override
  List<String>? apply(List<String> data, String change) => switch (change) {
    'gone' => throw const FormatException('gone'),
    _ when change.startsWith('add:') => {...data, change.substring(4)}.toList(),
    _ => null,
  };

  @override
  bool replacesData(Exception failure) => failure is FormatException;
}

void main() {
  // The notifier listens to the app's lifecycle, which needs the binding.
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  late _Server server;
  late ProviderContainer container;
  late AsyncNotifierProvider<_ListNotifier, List<String>> provider;

  setUp(() {
    server = _Server();
    provider = AsyncNotifierProvider(() => _ListNotifier(server));
    container = ProviderContainer.test(retry: (_, _) => null);
  });

  AsyncValue<List<String>> state() => container.read(provider);

  /// Starts the notifier: a provider without listeners is paused.
  void listen() => container.listen(provider, (_, _) {});

  /// Leaves the notifier with [data] loaded.
  Future<void> load(List<String> data) async {
    listen();
    server.changes.add('ready');
    await pumpEventQueue();
    server.fetches.single.complete(data);
    await pumpEventQueue();
  }

  /// Simulates the app going through [states], in order.
  void lifecycle(List<AppLifecycleState> states) {
    for (final state in states) {
      binding.handleAppLifecycleStateChanged(state);
    }
  }

  /// Sends the app to the background and brings it back.
  void comeBack() => lifecycle([
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ]);

  test('does not load until the subscription is confirmed', () async {
    listen();
    await pumpEventQueue();
    expect(server.fetches, isEmpty);

    server.changes.add('ready');
    await pumpEventQueue();
    expect(server.fetches, hasLength(1));
  });

  test('applies what arrives during the load on top of it', () async {
    listen();
    server.changes
      ..add('ready')
      ..add('add:b');
    await pumpEventQueue();
    server.fetches.single.complete(['a']);
    await pumpEventQueue();

    expect(state().value, ['a', 'b']);
    expect(server.fetches, hasLength(1));
  });

  test('many reloads asked during a load cost one more request', () async {
    await load(['a']);
    server.changes
      ..add('reload')
      ..add('reload')
      ..add('reload');
    await pumpEventQueue();
    unawaited(container.read(provider.notifier).reload());
    expect(server.fetches, hasLength(2));

    server.fetches[1].complete(['old']);
    await pumpEventQueue();
    expect(server.fetches, hasLength(3));
    expect(state().value, ['a']);

    server.fetches[2].complete(['new']);
    await pumpEventQueue();
    expect(server.fetches, hasLength(3));
    expect(state().value, ['new']);
  });

  test('a reload asked by the screen during the load is not lost', () async {
    listen();
    server.changes.add('ready');
    await pumpEventQueue();
    unawaited(container.read(provider.notifier).reload());
    server.fetches.single.complete(['old']);
    await pumpEventQueue();
    expect(server.fetches, hasLength(2));
  });

  test('a new confirmation, after the connection drops, loads again', () async {
    await load(['a']);
    server.changes.add('ready');
    await pumpEventQueue();
    expect(server.fetches, hasLength(2));
  });

  test('a failed reload keeps the data, unless the notifier says so', () async {
    await load(['a']);
    server.changes.add('reload');
    await pumpEventQueue();
    server.fetches[1].completeError(Exception('no connection'));
    await pumpEventQueue();
    expect(state().hasError, isFalse);
    expect(state().value, ['a']);

    server.changes.add('reload');
    await pumpEventQueue();
    server.fetches[2].completeError(const FormatException());
    await pumpEventQueue();
    expect(state().hasError, isTrue);
  });

  test('a change that leaves nothing to show becomes the error', () async {
    await load(['a']);
    server.changes.add('gone');
    await pumpEventQueue();
    expect(state().error, isFormatException);
    expect(server.fetches, hasLength(1));
  });

  test('closes the subscription when disposed', () async {
    await load(['a']);
    expect(server.changes.hasListener, isTrue);
    container.dispose();
    expect(server.changes.hasListener, isFalse);
  });

  test('coming back to the foreground loads again, keeping the data', () async {
    await load(['a']);
    comeBack();
    await pumpEventQueue();
    expect(server.fetches, hasLength(2));
    expect(state().isLoading, isFalse);
    expect(state().value, ['a']);

    server.fetches[1].complete(['b']);
    await pumpEventQueue();
    expect(state().value, ['b']);
  });

  test('a dialog on top of the app does not load again', () async {
    await load(['a']);
    lifecycle([AppLifecycleState.inactive, AppLifecycleState.resumed]);
    await pumpEventQueue();
    expect(server.fetches, hasLength(1));
  });

  test('coming back during the first load costs one more request', () async {
    listen();
    server.changes.add('ready');
    await pumpEventQueue();
    comeBack();
    comeBack();
    server.fetches.single.complete(['old']);
    await pumpEventQueue();
    expect(server.fetches, hasLength(2));

    server.fetches[1].complete(['new']);
    await pumpEventQueue();
    expect(server.fetches, hasLength(2));
    expect(state().value, ['new']);
  });

  test('stops listening to the lifecycle when disposed', () async {
    await load(['a']);
    container.dispose();
    comeBack();
    await pumpEventQueue();
    expect(server.fetches, hasLength(1));
  });
}
