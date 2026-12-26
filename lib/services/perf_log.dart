// services/perf_log.dart
//
// Hidden, off-by-default sanitized timing logger for diagnosing first-audio
// latency in release builds. Never logs URLs, cookies, or tokens.

import 'error_log_service.dart';

class PerfLog {
  /// Hidden flag — stays `false` for all normal users unless explicitly turned
  /// on via `Hive.box('AppPrefs').put('perfLogEnabled', true)`.
  static bool enabled = false;

  /// Records a single sanitized timing measurement when [enabled] is true.
  static Future<void> recordPhase({
    required String videoId,
    required String phase,
    required int durationMs,
    String? route,
    String? note,
  }) async {
    if (!enabled) return;
    final detail = [
      '${durationMs}ms',
      if (note != null && note.isNotEmpty) note,
    ].join(' ');
    await ErrorLogService.instance.recordPlaybackFailure(
      videoId: videoId,
      route: route,
      step: 'perf:$phase',
      detail: detail,
    );
  }
}
