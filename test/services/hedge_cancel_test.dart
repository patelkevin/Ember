import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ember/services/perf_log.dart';
import 'package:ember/services/stream_race.dart';

void main() {
  group('hedgeRace cancellation', () {
    test('does not start secondary when primary succeeds before delay', () async {
      var secondaryCalled = false;
      final sToken = HedgeCancelToken();
      final winner = await hedgeRace<String>(
        primary: () async {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          return 'primary';
        },
        secondary: () async {
          secondaryCalled = true;
          return 'secondary';
        },
        secondaryToken: sToken,
        delay: const Duration(milliseconds: 200),
      );
      expect(winner, 'primary');
      expect(secondaryCalled, isFalse);
      expect(sToken.isCancelled, isTrue);
    });

    test('cancels losing primary token immediately when secondary wins',
        () async {
      final pToken = HedgeCancelToken();
      final sToken = HedgeCancelToken();
      final primaryCompleter = Completer<String?>();
      final winner = await hedgeRace<String>(
        primary: () => primaryCompleter.future,
        secondary: () async {
          await Future<void>.delayed(const Duration(milliseconds: 10));
          return 'secondary';
        },
        primaryToken: pToken,
        secondaryToken: sToken,
        delay: const Duration(milliseconds: 20),
      );
      expect(winner, 'secondary');
      expect(pToken.isCancelled, isTrue);
      expect(sToken.isCancelled, isFalse);
      primaryCompleter.complete('late-primary');
    });

    test('starts secondary immediately if primary fails before delay', () async {
      final sw = Stopwatch()..start();
      final winner = await hedgeRace<String>(
        primary: () async => null,
        secondary: () async => 'fallback',
        delay: const Duration(seconds: 5),
      );
      sw.stop();
      expect(winner, 'fallback');
      expect(sw.elapsedMilliseconds, lessThan(500));
    });
  });

  test('PerfLog is hidden and disabled by default', () async {
    expect(PerfLog.enabled, isFalse);
    // Should return cleanly as a no-op without throwing.
    await PerfLog.recordPhase(
      videoId: 'abc',
      phase: 'player',
      durationMs: 120,
    );
  });
}
