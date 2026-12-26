// services/stream_race.dart
//
// Small concurrency helpers for low-latency stream resolution:
//   - InFlightCoalescer<K, V>: shares a single in-flight Future per key so
//     concurrent prefetch and playByIndex calls never double-fetch.
//   - HedgeCancelToken: cooperatively cancels the losing hedge request as soon
//     as the winner succeeds.
//   - hedgeRace<T>: starts a primary attempt and, if it has not returned a
//     non-null result within [delay], launches a secondary attempt concurrently
//     and resolves with whichever succeeds first (cancelling the loser).

import 'dart:async';

class InFlightCoalescer<K, V> {
  final Map<K, Future<V>> _active = <K, Future<V>>{};

  int get activeCount => _active.length;

  Future<V> run(K key, Future<V> Function() task) {
    final existing = _active[key];
    if (existing != null) return existing;
    late final Future<V> future;
    future = task().whenComplete(() {
      if (identical(_active[key], future)) {
        _active.remove(key);
      }
    });
    _active[key] = future;
    return future;
  }
}

/// Cooperative cancellation token passed to each leg of [hedgeRace].
class HedgeCancelToken {
  bool _cancelled = false;
  final List<void Function()> _listeners = <void Function()>[];

  bool get isCancelled => _cancelled;

  void addListener(void Function() cb) {
    if (_cancelled) {
      cb();
      return;
    }
    _listeners.add(cb);
  }

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    final copy = List<void Function()>.from(_listeners);
    _listeners.clear();
    for (final cb in copy) {
      try {
        cb();
      } catch (_) {}
    }
  }
}

/// Runs [primary] and, if it has not produced a non-null result within [delay],
/// launches [secondary] concurrently. Resolves with the first non-null result
/// and immediately cancels the losing leg's [HedgeCancelToken].
Future<T?> hedgeRace<T>({
  required Future<T?> Function() primary,
  required Future<T?> Function() secondary,
  HedgeCancelToken? primaryToken,
  HedgeCancelToken? secondaryToken,
  Duration delay = const Duration(milliseconds: 1500),
}) {
  final completer = Completer<T?>();
  final pToken = primaryToken ?? HedgeCancelToken();
  final sToken = secondaryToken ?? HedgeCancelToken();
  var remaining = 1;
  var secondaryStarted = false;
  Timer? timer;

  late void Function() startSecondary;

  void finishIfDone() {
    if (!completer.isCompleted && remaining == 0) {
      completer.complete(null);
    }
  }

  void runTask(
    Future<T?> Function() task, {
    required bool isPrimary,
  }) {
    task().then((result) {
      if (result != null && !completer.isCompleted) {
        timer?.cancel();
        // Cancel the losing request immediately so it doesn't keep running.
        if (isPrimary) {
          sToken.cancel();
        } else {
          pToken.cancel();
        }
        completer.complete(result);
        return;
      }
      remaining--;
      // If primary failed before the hedge timer fired, start secondary right away.
      if (!secondaryStarted && !completer.isCompleted) {
        timer?.cancel();
        startSecondary();
        return;
      }
      finishIfDone();
    }).catchError((Object _) {
      remaining--;
      if (!secondaryStarted && !completer.isCompleted) {
        timer?.cancel();
        startSecondary();
        return;
      }
      finishIfDone();
    });
  }

  startSecondary = () {
    if (secondaryStarted || completer.isCompleted) return;
    secondaryStarted = true;
    remaining++;
    runTask(secondary, isPrimary: false);
  };

  timer = Timer(delay, startSecondary);
  runTask(primary, isPrimary: true);
  return completer.future;
}
