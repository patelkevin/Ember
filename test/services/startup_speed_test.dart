import 'package:flutter_test/flutter_test.dart';
import 'package:ember/services/client_health.dart';
import 'package:ember/services/stream_service.dart';

void main() {
  group('StreamProvider.isStreamUrlExpired', () {
    final now = DateTime.utc(2026, 12, 25, 12, 0);

    test('returns false when expire is well in the future', () {
      final exp = now.add(const Duration(hours: 2)).millisecondsSinceEpoch ~/ 1000;
      expect(
        StreamProvider.isStreamUrlExpired(
          'https://rr1.googlevideo.com/videoplayback?expire=$exp',
          now: now,
        ),
        isFalse,
      );
    });

    test('returns true when expired or inside 2-minute safety margin', () {
      final past =
          now.subtract(const Duration(seconds: 10)).millisecondsSinceEpoch ~/ 1000;
      final soon =
          now.add(const Duration(seconds: 60)).millisecondsSinceEpoch ~/ 1000;
      expect(
        StreamProvider.isStreamUrlExpired(
          'https://rr1.googlevideo.com/videoplayback?expire=$past',
          now: now,
        ),
        isTrue,
      );
      expect(
        StreamProvider.isStreamUrlExpired(
          'https://rr1.googlevideo.com/videoplayback?expire=$soon',
          now: now,
        ),
        isTrue,
      );
    });

    test('returns false when expire param is absent', () {
      expect(
        StreamProvider.isStreamUrlExpired(
          'https://rr1.googlevideo.com/videoplayback?itag=251',
          now: now,
        ),
        isFalse,
      );
    });
  });

  group('ClientHealthTracker persistence', () {
    test('restores matching networkSig within 30-minute TTL', () {
      var clock = DateTime.utc(2026, 12, 25, 12, 0);
      final src = ClientHealthTracker(clock: () => clock);
      src.recordSuccess('ANDROID_VR 1.65.10');
      final saved = src.toMap(networkSig: 'wifi-home');

      clock = clock.add(const Duration(minutes: 15));
      final dst = ClientHealthTracker(clock: () => clock);
      final ok = dst.applyPersistedMap(saved, currentNetworkSig: 'wifi-home');
      expect(ok, isTrue);
      expect(dst.lastWorkingClient, 'ANDROID_VR 1.65.10');
    });

    test('rejects expired snapshot (>30 min) or different networkSig', () {
      var clock = DateTime.utc(2026, 12, 25, 12, 0);
      final src = ClientHealthTracker(clock: () => clock);
      src.recordSuccess('ANDROID_VR 1.65.10');
      final saved = src.toMap(networkSig: 'wifi-home');

      // Different network must reject immediately.
      final diffNet = ClientHealthTracker(clock: () => clock);
      expect(
        diffNet.applyPersistedMap(saved, currentNetworkSig: 'mobile-5g'),
        isFalse,
      );
      expect(diffNet.lastWorkingClient, isNull);

      // Expired snapshot must reject.
      clock = clock.add(const Duration(minutes: 31));
      final expired = ClientHealthTracker(clock: () => clock);
      expect(
        expired.applyPersistedMap(saved, currentNetworkSig: 'wifi-home'),
        isFalse,
      );
      expect(expired.lastWorkingClient, isNull);
    });
  });

  group('StreamProvider session persistence', () {
    test('rejects expired or cookie-only maps', () {
      final now = DateTime.utc(2026, 12, 25, 12, 0);
      expect(
        StreamProvider.restoreSessionMap(
          {
            'visitorData': 'abc',
            'savedAtMs':
                now.subtract(const Duration(hours: 7)).millisecondsSinceEpoch,
          },
          now: now,
        ),
        isFalse,
      );
      expect(
        StreamProvider.restoreSessionMap(
          {
            'visitorData': 'abc',
            'sts': '12345',
            'savedAtMs':
                now.subtract(const Duration(hours: 1)).millisecondsSinceEpoch,
          },
          now: now,
        ),
        isTrue,
      );
      final exported = StreamProvider.exportSessionMap(now: now);
      expect(exported, isNotNull);
      expect(exported!.containsKey('cookie'), isFalse);
    });
  });
}
