import 'package:flutter_test/flutter_test.dart';
import 'package:ember/models/hm_streaming_data.dart';
import 'package:ember/services/playback_retry.dart';
import 'package:ember/services/stream_service.dart';

void main() {
  group('StreamProvider client chain', () {
    test('uses VISIONOS then ANDROID_VR 1.65.10 and excludes retired 1.43.32',
        () {
      expect(
        StreamProvider.clientIds,
        equals(['VISIONOS 1.02', 'ANDROID_VR 1.65.10']),
      );
      expect(
        StreamProvider.clientIds.contains('ANDROID_VR 1.43.32'),
        isFalse,
      );
    });
  });

  group('PlaybackRetryTracker', () {
    test('rotates failed clients and caps retries at 3', () {
      final tracker = PlaybackRetryTracker();

      final r1 = tracker.recordFailure(
        videoId: 'vid1',
        clientId: 'VISIONOS 1.02',
      );
      expect(r1.canRetry, isTrue);
      expect(r1.attempt, 1);
      expect(r1.skipClients, equals({'VISIONOS 1.02'}));

      final r2 = tracker.recordFailure(
        videoId: 'vid1',
        clientId: 'ANDROID_VR 1.65.10',
      );
      expect(r2.canRetry, isTrue);
      expect(r2.attempt, 2);
      expect(
        r2.skipClients,
        equals({'VISIONOS 1.02', 'ANDROID_VR 1.65.10'}),
      );

      final r3 = tracker.recordFailure(
        videoId: 'vid1',
        clientId: 'explode',
      );
      expect(r3.canRetry, isTrue);
      expect(r3.attempt, 3);
      expect(
        r3.skipClients,
        equals({'VISIONOS 1.02', 'ANDROID_VR 1.65.10', 'explode'}),
      );

      final r4 = tracker.recordFailure(
        videoId: 'vid1',
        clientId: 'explode',
      );
      expect(r4.canRetry, isFalse);
      expect(r4.attempt, 4);
    });

    test('tracks retries independently per track', () {
      final tracker = PlaybackRetryTracker();
      tracker.recordFailure(videoId: 'a', clientId: 'VISIONOS 1.02');
      tracker.recordFailure(videoId: 'a', clientId: 'ANDROID_VR 1.65.10');

      final b = tracker.recordFailure(videoId: 'b', clientId: 'VISIONOS 1.02');
      expect(b.canRetry, isTrue);
      expect(b.attempt, 1);
      expect(b.skipClients, equals({'VISIONOS 1.02'}));
      expect(tracker.attemptsFor('a'), 2);
    });

    test('reset clears attempts and failed clients for a track', () {
      final tracker = PlaybackRetryTracker();
      tracker.recordFailure(videoId: 'a', clientId: 'VISIONOS 1.02');
      tracker.recordFailure(videoId: 'a', clientId: 'ANDROID_VR 1.65.10');
      tracker.reset('a');

      expect(tracker.attemptsFor('a'), 0);
      expect(tracker.failedClientsFor('a'), isEmpty);

      final after = tracker.recordFailure(videoId: 'a', clientId: 'VISIONOS 1.02');
      expect(after.canRetry, isTrue);
      expect(after.attempt, 1);
    });
  });

  group('HMStreamingData metadata', () {
    test('preserves clientId and userAgent from json', () {
      final data = HMStreamingData.fromJson({
        'playable': true,
        'statusMSG': 'OK',
        'clientId': 'VISIONOS 1.02',
        'userAgent': 'TestUA/1.0',
        'formats': [],
      });
      expect(data.clientId, 'VISIONOS 1.02');
      expect(data.userAgent, 'TestUA/1.0');
    });

    test('handles legacy cache entries without clientId or userAgent', () {
      final data = HMStreamingData.fromJson({
        'playable': true,
        'statusMSG': 'OK',
        'formats': [],
      });
      expect(data.clientId, isNull);
      expect(data.userAgent, isNull);
    });
  });
}
