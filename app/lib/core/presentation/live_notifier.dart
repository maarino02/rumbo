import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Base of the notifiers whose data is kept up to date in real time: [T] is
/// the data and [C] what the subscription reports about it.
///
/// It subscribes first and loads after (ADR-0003): a change that happens in
/// between then arrives through the subscription and is not lost. Each
/// notifier says what to listen to, how to load, and what a change means.
///
/// It also loads again each time the app comes back to the foreground: a
/// channel may miss changes while the app is in the background, or not
/// rejoin when it returns.
abstract class LiveNotifier<T extends Object, C extends Object>
    extends AsyncNotifier<T> {
  /// How long the first load waits for the subscription. Past it, the data is
  /// loaded anyway: a late confirmation loads it again.
  static const subscribeTimeout = Duration(seconds: 5);

  /// The fetch that is running, if any.
  _Fetch<C>? _fetching;

  /// The reload that is running, if any, so that a second one can wait for
  /// it instead of fetching at the same time.
  Future<void>? _reloading;

  /// The reload that is running, if any: it will replace the data. A notifier
  /// that changes the data in other ways has to wait for it.
  @protected
  Future<void>? get reloading => _reloading;

  /// Opens the subscription. Called while building, so it can `ref.watch`.
  @protected
  Stream<C> watchChanges();

  /// Loads the data from the server.
  @protected
  Future<T> fetch();

  /// Whether [change] only says that the subscription is ready. Changes may
  /// have been missed before it, so it must also make [apply] return `null`.
  @protected
  bool isSubscribed(C change);

  /// [data] with [change] applied (the same object if nothing changes), or
  /// `null` if only loading again can tell. Throws an [Exception] if the
  /// change leaves nothing to show: the state becomes that error.
  ///
  /// It must be idempotent: the fetch may have read the change already.
  @protected
  T? apply(T data, C change);

  /// Whether a failed [reload] replaces the data on screen. By default it
  /// stays: the next change, or pulling to refresh, tries again.
  @protected
  bool replacesData(Exception failure) => false;

  @override
  Future<T> build() async {
    final fetching = _fetching = _Fetch<C>();
    final subscribed = Completer<void>();
    final subscription = watchChanges().listen((change) {
      if (isSubscribed(change) && !subscribed.isCompleted) {
        subscribed.complete();
      } else {
        onChange(change);
      }
    });
    // Past the timeout the wait ends as if the subscription had been
    // confirmed, so a confirmation that comes later counts as a new one, and
    // loads the data again.
    final timeout = Timer(subscribeTimeout, () {
      if (!subscribed.isCompleted) subscribed.complete();
    });
    // Closes the channel when no screen uses the data, and also before this
    // method runs again after an invalidate.
    // Shown, not resumed: a system dialog on top of the app also makes it
    // inactive, and coming back from it does not need a reload.
    final lifecycle = AppLifecycleListener(onShow: () => unawaited(reload()));
    ref
      ..onDispose(subscription.cancel)
      ..onDispose(timeout.cancel)
      ..onDispose(lifecycle.dispose);

    await subscribed.future;
    timeout.cancel();
    return _fetch(fetching);
  }

  /// Loads the data again without showing it as loading, and without closing
  /// the subscription. If it fails, see [replacesData].
  Future<void> reload() {
    if (_fetching case final fetching?) {
      // It fetches once more when it ends, so any number of reloads asked
      // meanwhile cost a single request.
      fetching.again = true;
      return _reloading ?? Future.value();
    }
    return _reloading = _reload(_fetching = _Fetch<C>());
  }

  Future<void> _reload(_Fetch<C> fetching) async {
    try {
      final data = await _fetch(fetching);
      if (ref.mounted) state = AsyncData(data);
    } on Exception catch (failure, stackTrace) {
      if (ref.mounted && replacesData(failure)) {
        state = AsyncError(failure, stackTrace);
      }
    } finally {
      _reloading = null;
    }
  }

  /// Fetches the data and applies the changes queued meanwhile, fetching
  /// again while any of them asks for it. No change can slip in between the
  /// end of the fetch and the caller setting the state: both happen in the
  /// same run of the event loop.
  Future<T> _fetch(_Fetch<C> fetching) async {
    try {
      while (true) {
        fetching.again = false;
        var data = await fetch();
        for (final change in fetching.queue) {
          final applied = apply(data, change);
          if (applied == null) {
            fetching.again = true;
          } else {
            data = applied;
          }
        }
        fetching.queue.clear();
        if (!fetching.again) return data;
      }
    } finally {
      // Only if no new build has started its own fetch meanwhile.
      if (identical(_fetching, fetching)) _fetching = null;
    }
  }

  /// Applies a change to the data on screen, or queues it while a fetch is
  /// running. The notifiers also call it with what the user did, without
  /// waiting for the notice: it works even if Realtime is down, and the
  /// notice then changes nothing.
  @protected
  void onChange(C change) {
    if (_fetching case final fetching?) {
      fetching.queue.add(change);
      return;
    }
    final data = state.value;
    final T? applied;
    try {
      // Without data (the first load failed) there is nothing to merge into,
      // but a reload may bring it.
      applied = data == null ? null : apply(data, change);
    } on Exception catch (failure, stackTrace) {
      state = AsyncError(failure, stackTrace);
      return;
    }
    if (applied == null) {
      unawaited(reload());
    } else if (!identical(applied, data)) {
      state = AsyncData(applied);
    }
  }
}

/// A fetch in progress.
class _Fetch<C> {
  /// The changes that arrived meanwhile, to apply on top of what it returns.
  final queue = <C>[];

  /// Whether a reload was asked for meanwhile.
  bool again = false;
}
