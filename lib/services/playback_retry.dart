// services/playback_retry.dart
//
// Tracks per-track playback retry attempts and failed stream clients so a
// broken/403 stream rotates through remaining clients and stops after
// [maxRetries] instead of looping forever.

class PlaybackRetryResult {
  final bool canRetry;
  final int attempt;
  final Set<String> skipClients;

  const PlaybackRetryResult({
    required this.canRetry,
    required this.attempt,
    required this.skipClients,
  });
}

class PlaybackRetryTracker {
  static const int maxRetries = 3;

  final Map<String, int> _attempts = {};
  final Map<String, Set<String>> _failedClients = {};

  /// Record a playback/source error for [videoId] and the [clientId] that
  /// served its stream URL (if known).
  ///
  /// Returns `canRetry: true` for retries 1..[maxRetries], and `false` once
  /// [maxRetries] has been exceeded.
  PlaybackRetryResult recordFailure({
    required String videoId,
    String? clientId,
  }) {
    final nextAttempt = (_attempts[videoId] ?? 0) + 1;
    _attempts[videoId] = nextAttempt;

    final skipped = _failedClients.putIfAbsent(videoId, () => <String>{});
    if (clientId != null && clientId.isNotEmpty) {
      skipped.add(clientId);
    }

    return PlaybackRetryResult(
      canRetry: nextAttempt <= maxRetries,
      attempt: nextAttempt,
      skipClients: Set<String>.unmodifiable(skipped),
    );
  }

  /// Current failed client IDs for [videoId].
  Set<String> failedClientsFor(String videoId) =>
      Set<String>.unmodifiable(_failedClients[videoId] ?? const <String>{});

  /// Current retry count for [videoId].
  int attemptsFor(String videoId) => _attempts[videoId] ?? 0;

  /// Reset retry state when playback succeeds or the user explicitly retries.
  void reset(String videoId) {
    _attempts.remove(videoId);
    _failedClients.remove(videoId);
  }

  void clear() {
    _attempts.clear();
    _failedClients.clear();
  }
}

/// Classifies playback failures into clear, user-facing recovery messages.
class PlaybackFailureClassifier {
  PlaybackFailureClassifier._();

  static const String noInternet = 'No internet connection';
  static const String youtubeUnavailable =
      'YouTube playback is temporarily unavailable';
  static const String generic = "Couldn't play this song";

  static bool isNetworkError(Object error) {
    final s = error.toString().toLowerCase();
    return s.contains('socketexception') ||
        s.contains('failed host lookup') ||
        s.contains('network is unreachable') ||
        s.contains('connection reset') ||
        s.contains('connection refused') ||
        s.contains('software caused connection abort');
  }

  static String classify({
    Object? error,
    bool allRoutesFailed = false,
  }) {
    if (error != null && isNetworkError(error)) return noInternet;
    if (allRoutesFailed) return youtubeUnavailable;
    return generic;
  }
}
