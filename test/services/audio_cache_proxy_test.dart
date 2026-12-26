import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ember/services/audio_proxy_server.dart';
import 'package:ember/services/audio_stream_cache.dart';
import 'package:ember/services/client_health.dart';

void main() {
  group('AudioStreamCache (Stage B)', () {
    late Directory tmpDir;

    setUp(() async {
      tmpDir = await Directory.systemTemp.createTemp('ember_cache_test_');
    });

    tearDown(() async {
      if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
    });

    test('preloads prefix, skips file:// downloads, and reads ranges',
        () async {
      final cache = AudioStreamCache(rootDir: tmpDir, defaultPreloadBytes: 10);
      final skipped = await cache.preloadPrefix(
        videoId: 'local1',
        url: 'file:///sdcard/song.m4a',
      );
      expect(skipped, isFalse);

      final client = MockClient((req) async {
        expect(req.headers['Range'], 'bytes=0-9');
        expect(req.headers['User-Agent'], 'TestUA');
        return http.Response.bytes(
          Uint8List.fromList([0, 1, 2, 3, 4, 5, 6, 7, 8, 9]),
          206,
          headers: {
            'content-type': 'audio/mp4',
            'content-range': 'bytes 0-9/100',
          },
        );
      });

      final ok = await cache.preloadPrefix(
        videoId: 'vidA',
        url: 'https://example.com/audio',
        userAgent: 'TestUA',
        client: client,
      );
      expect(ok, isTrue);
      expect(await cache.hasPrefix('vidA'), isTrue);

      final slice = await cache.readPrefix('vidA', start: 2, endInclusive: 5);
      expect(slice, Uint8List.fromList([2, 3, 4, 5]));
    });

    test('evicts least-recently-used entries over maxCacheBytes', () async {
      var now = DateTime(2026, 1, 1, 12, 0);
      final cache = AudioStreamCache(
        rootDir: tmpDir,
        maxCacheBytes: 10,
        clock: () => now,
      );

      await cache.putPrefix(
        videoId: 'old',
        bytes: Uint8List(6),
        contentType: 'audio/mp4',
      );
      now = now.add(const Duration(minutes: 1));
      await cache.putPrefix(
        videoId: 'mid',
        bytes: Uint8List(4),
        contentType: 'audio/mp4',
      );
      // Touch 'old' so 'mid' becomes LRU.
      now = now.add(const Duration(minutes: 1));
      await cache.readPrefix('old', start: 0, endInclusive: 0);
      // Wait for unawaited metadata write to flush.
      await Future<void>.delayed(const Duration(milliseconds: 50));

      now = now.add(const Duration(minutes: 1));
      await cache.putPrefix(
        videoId: 'new',
        bytes: Uint8List(4),
        contentType: 'audio/mp4',
      );

      expect(await cache.hasPrefix('old'), isTrue);
      expect(await cache.hasPrefix('mid'), isFalse);
      expect(await cache.hasPrefix('new'), isTrue);
      expect(await cache.totalBytes(), 10);

      await cache.clear();
      expect(await cache.totalBytes(), 0);
    });
  });

  group('AudioProxyServer (Stages B + C)', () {
    late Directory tmpDir;
    late AudioStreamCache cache;
    late AudioProxyServer proxy;

    setUp(() async {
      tmpDir = await Directory.systemTemp.createTemp('ember_proxy_test_');
      cache = AudioStreamCache(rootDir: tmpDir);
    });

    tearDown(() async {
      await proxy.dispose();
      if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
    });

    test('serves cached prefix then fetches remaining bytes in Range chunks',
        () async {
      await cache.putPrefix(
        videoId: 'trk1',
        bytes: Uint8List.fromList([10, 11, 12, 13]),
        contentType: 'audio/mp4',
        totalLength: 8,
      );

      final upstreamRanges = <String>[];
      final mockClient = MockClient((req) async {
        final range = req.headers['Range'] ?? '';
        upstreamRanges.add(range);
        expect(req.headers['User-Agent'], 'VisionUA');
        return http.Response.bytes(
          Uint8List.fromList([14, 15, 16, 17]),
          206,
          headers: {'content-type': 'audio/mp4'},
        );
      });

      proxy = AudioProxyServer(cache: cache, client: mockClient);
      final uri = await proxy.registerAndUrl(
        videoId: 'trk1',
        upstreamUrl: 'https://rr1---sn-test.googlevideo.com/audio',
        userAgent: 'VisionUA',
        clientId: 'VISIONOS 1.02',
        totalLength: 8,
      );

      // Missing/invalid session token must be rejected with 403.
      final badUri = uri.replace(path: '/stream/badtoken/trk1');
      final badRes = await http.get(badUri);
      expect(badRes.statusCode, 403);

      final res = await http.get(uri, headers: {'Range': 'bytes=0-7'});
      expect(res.statusCode, 206);
      expect(res.bodyBytes, Uint8List.fromList([10, 11, 12, 13, 14, 15, 16, 17]));
      expect(upstreamRanges, ['bytes=4-7']);
    });

    test('uses 512 KiB chunk size for ANDROID_VR and 1 MiB otherwise', () {
      proxy = AudioProxyServer(cache: cache);
      expect(AudioProxyServer.chunkSizeFor('ANDROID_VR 1.65.10'), 512 * 1024);
      expect(AudioProxyServer.chunkSizeFor('VISIONOS 1.02'), 1024 * 1024);
    });
  });

  group('StreamUrlValidator (Stage D 1 MiB boundary probe)', () {
    test('probes 1 MiB offset reading 16 KiB for tracks over 1 MiB', () async {
      String? seenRange;
      final client = MockClient((req) async {
        seenRange = req.headers['Range'];
        return http.Response.bytes(
          Uint8List(16 * 1024),
          206,
          headers: {'content-type': 'audio/webm'},
        );
      });

      final ok = await StreamUrlValidator.validate(
        'https://example.com/audio',
        userAgent: 'TestUA',
        clientId: 'VISIONOS 1.02',
        contentLength: 3 * 1024 * 1024,
        client: client,
      );

      expect(ok, isTrue);
      expect(seenRange, 'bytes=1048576-1064959');
    });

    test('rejects non-audio content-type at boundary', () async {
      final client = MockClient((_) async {
        return http.Response(
          '<html>blocked</html>',
          200,
          headers: {'content-type': 'text/html'},
        );
      });

      final ok = await StreamUrlValidator.validate(
        'https://example.com/audio',
        contentLength: 3 * 1024 * 1024,
        client: client,
      );

      expect(ok, isFalse);
    });
  });
}
