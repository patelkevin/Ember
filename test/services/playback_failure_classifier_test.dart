import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ember/services/playback_retry.dart';

void main() {
  group('PlaybackFailureClassifier', () {
    test('detects offline / socket errors', () {
      expect(
        PlaybackFailureClassifier.classify(
          error: const SocketException('Failed host lookup: youtube.com'),
        ),
        PlaybackFailureClassifier.noInternet,
      );
      expect(
        PlaybackFailureClassifier.isNetworkError(
          Exception('Network is unreachable'),
        ),
        isTrue,
      );
    });

    test('reports YouTube unavailable when all routes failed', () {
      expect(
        PlaybackFailureClassifier.classify(
          error: Exception('HTTP 403'),
          allRoutesFailed: true,
        ),
        PlaybackFailureClassifier.youtubeUnavailable,
      );
    });

    test('falls back to generic message otherwise', () {
      expect(
        PlaybackFailureClassifier.classify(
          error: Exception('decode error'),
          allRoutesFailed: false,
        ),
        PlaybackFailureClassifier.generic,
      );
    });
  });
}
