import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ember/services/client_health.dart';
import 'package:ember/services/prefetch_queue.dart';
import 'package:ember/services/stream_race.dart';

void main() {
  group('ClientHealthTracker', () {
    test('never promotes explode ahead of healthy direct clients', () {
      var now = DateTime(2026, 1, 1, 12, 0);
      final tracker = ClientHealthTracker(clock: () => now);
      const candidates = ['VISIONOS 1.02', 'ANDROID_VR 1.65.10', 'explode'];

      expect(tracker.orderClients(candidates), candidates);

      // Even after explode succeeds, healthy direct clients stay first.
      tracker.recordSuccess('explode');
      expect(tracker.orderClients(candidates), candidates);

      // A working direct client IS promoted ahead of other direct clients.
      tracker.recordSuccess('ANDROID_VR 1.65.10');
      expect(tracker.orderClients(candidates), [
        'ANDROID_VR 1.65.10',
        'VISIONOS 1.02',
        'explode',
      ]);
    });

    test('cools down failed direct client for 10 minutes then retries', () {
      var now = DateTime(2026, 1, 1, 12, 0);
      final tracker = ClientHealthTracker(clock: () => now);
      const candidates = ['VISIONOS 1.02', 'ANDROID_VR 1.65.10', 'explode'];

      tracker.recordFailure('VISIONOS 1.02');
      expect(tracker.isCoolingDown('VISIONOS 1.02'), isTrue);
      expect(tracker.orderClients(candidates), [
        'ANDROID_VR 1.65.10',
        'explode',
      ]);

      now = now.add(const Duration(minutes: 9, seconds: 59));
      expect(tracker.isCoolingDown('VISIONOS 1.02'), isTrue);

      now = now.add(const Duration(seconds: 1));
      expect(tracker.isCoolingDown('VISIONOS 1.02'), isFalse);
      expect(tracker.orderClients(candidates), candidates);
    });

    test('keeps explode fallback eligible even when marked failed', () {
      final tracker = ClientHealthTracker();
      const candidates = ['VISIONOS 1.02', 'explode'];

      tracker.recordFailure('VISIONOS 1.02');
      tracker.recordFailure('explode');

      expect(tracker.orderClients(candidates), ['explode']);
    });

    test('reset and snapshot round-trip preserve and clear state', () {
      var now = DateTime(2026, 1, 1, 12, 0);
      final tracker = ClientHealthTracker(clock: () => now);
      tracker.recordSuccess('explode');
      tracker.recordFailure('VISIONOS 1.02');

      final restored = ClientHealthTracker(clock: () => now)
        ..applyMap(tracker.toMap());
      expect(restored.lastWorkingClient, 'explode');
      expect(restored.isCoolingDown('VISIONOS 1.02'), isTrue);

      restored.reset();
      expect(restored.lastWorkingClient, isNull);
      expect(restored.isCoolingDown('VISIONOS 1.02'), isFalse);
    });
  });

  group('StreamUrlValidator', () {
    test('sends Range bytes=0-1 and User-Agent and accepts 206', () async {
      String? seenRange;
      String? seenUa;
      final client = MockClient((req) async {
        seenRange = req.headers['Range'];
        seenUa = req.headers['User-Agent'];
        return http.Response.bytes(utf8.encode('ab'), 206);
      });

      final ok = await StreamUrlValidator.validate(
        'https://example.com/audio',
        userAgent: 'TestAgent/1.0',
        clientId: 'VISIONOS 1.02',
        client: client,
      );

      expect(ok, isTrue);
      expect(seenRange, 'bytes=0-1');
      expect(seenUa, 'TestAgent/1.0');
    });

    test('rejects HTTP 403', () async {
      final client = MockClient((_) async => http.Response('forbidden', 403));
      final ok = await StreamUrlValidator.validate(
        'https://example.com/audio',
        clientId: 'VISIONOS 1.02',
        client: client,
      );
      expect(ok, isFalse);
    });

    test('rejects on timeout', () async {
      final client = MockClient((_) async {
        await Future<void>.delayed(const Duration(milliseconds: 200));
        return http.Response('ok', 206);
      });
      final ok = await StreamUrlValidator.validate(
        'https://example.com/audio',
        clientId: 'VISIONOS 1.02',
        timeout: const Duration(milliseconds: 30),
        client: client,
      );
      expect(ok, isFalse);
    });
  });

  group('PrefetchCoordinator', () {
    test('prefetches at most 2 unique queue items in order', () async {
      final coord = PrefetchCoordinator();
      final visited = <String>[];

      await coord.run(
        videoIds: ['a', 'a', 'b', 'c'],
        resolveAndValidate: (id, _) async {
          visited.add(id);
          return true;
        },
      );

      expect(visited, ['a', 'b']);
    });

    test('cancels remaining items when queue changes', () async {
      final coord = PrefetchCoordinator();
      final visited = <String>[];

      await coord.run(
        videoIds: ['a', 'b'],
        resolveAndValidate: (id, _) async {
          visited.add(id);
          coord.cancel(); // simulates queue change mid-prefetch
          return true;
        },
      );

      expect(visited, ['a']);
    });

    test('stops immediately when resolveAndValidate returns false', () async {
      final coord = PrefetchCoordinator();
      final visited = <String>[];

      await coord.run(
        videoIds: ['a', 'b'],
        resolveAndValidate: (id, _) async {
          visited.add(id);
          return false;
        },
      );

      expect(visited, ['a']);
    });
  });

  group('InFlightCoalescer', () {
    test('shares one in-flight Future per key', () async {
      final coalescer = InFlightCoalescer<String, String>();
      var calls = 0;

      Future<String> work() async {
        calls++;
        await Future<void>.delayed(const Duration(milliseconds: 30));
        return 'ok-$calls';
      }

      final results = await Future.wait([
        coalescer.run('vid1', work),
        coalescer.run('vid1', work),
      ]);

      expect(calls, 1);
      expect(results, ['ok-1', 'ok-1']);
      expect(coalescer.activeCount, 0);
    });
  });

  group('hedgeRace', () {
    test('starts secondary after delay and returns first valid winner',
        () async {
      var secondaryStarted = false;
      final winner = await hedgeRace<String>(
        primary: () async {
          await Future<void>.delayed(const Duration(milliseconds: 120));
          return 'primary';
        },
        secondary: () async {
          secondaryStarted = true;
          await Future<void>.delayed(const Duration(milliseconds: 10));
          return 'secondary';
        },
        delay: const Duration(milliseconds: 25),
      );

      expect(secondaryStarted, isTrue);
      expect(winner, 'secondary');
    });

    test('starts secondary immediately when primary returns null', () async {
      final sw = Stopwatch()..start();
      final winner = await hedgeRace<String>(
        primary: () async => null,
        secondary: () async => 'fallback',
        delay: const Duration(seconds: 2),
      );
      sw.stop();

      expect(winner, 'fallback');
      expect(sw.elapsedMilliseconds, lessThan(500));
    });
  });
}
