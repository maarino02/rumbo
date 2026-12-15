import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rumbo/core/clock_provider.dart';

/// The current time, updated every [NowNotifier.interval], for what changes
/// on screen just because time passes ("hace 5 min", a window that opens).
/// The timer only runs while a screen uses it.
final nowProvider = NotifierProvider.autoDispose<NowNotifier, DateTime>(
  NowNotifier.new,
);

class NowNotifier extends Notifier<DateTime> {
  static const interval = Duration(seconds: 30);

  @override
  DateTime build() {
    final clock = ref.watch(clockProvider);
    final timer = Timer.periodic(interval, (_) => state = clock());
    ref.onDispose(timer.cancel);
    return clock();
  }
}
