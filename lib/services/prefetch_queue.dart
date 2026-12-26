// services/prefetch_queue.dart
//
// Background prefetch coordinator for the next 1-2 queue items.
// Cancels immediately on queue changes via a generation token and never blocks
// active playback.

class PrefetchCoordinator {
  static const int maxItems = 2;

  int _generation = 0;

  int get generation => _generation;

  /// Cancel any in-flight prefetch chain.
  int cancel() => ++_generation;

  /// True while [token] is still the active generation.
  bool isActive(int token) => token == _generation;

  /// Resolve and validate up to [maxItems] unique non-empty [videoIds]
  /// sequentially in the background. Aborts cleanly as soon as [cancel] is
  /// called or [resolveAndValidate] returns `false` (cooldown / error).
  Future<void> run({
    required List<String> videoIds,
    required Future<bool> Function(
      String videoId,
      bool Function() isCancelled,
    ) resolveAndValidate,
  }) async {
    final token = cancel();
    final unique = <String>[];
    final seen = <String>{};
    for (final id in videoIds) {
      if (id.isEmpty || !seen.add(id)) continue;
      unique.add(id);
      if (unique.length >= maxItems) break;
    }

    for (final id in unique) {
      if (!isActive(token)) return;
      final keepGoing = await resolveAndValidate(id, () => !isActive(token));
      if (!keepGoing || !isActive(token)) return;
    }
  }
}
