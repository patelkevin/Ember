import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ember/services/audio_proxy_server.dart';
import 'package:ember/services/audio_stream_cache.dart';

void main() {
  late Directory tempDir;
  late AudioStreamCache cache;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('ember_streaming_fix_');
    cache = AudioStreamCache(rootDir: tempDir);
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('AudioCacheEntryMeta preserves networkSig across JSON round-trip', () {
    const meta = AudioCacheEntryMeta(
      contentType: 'audio/mp4',
      cachedBytes: 1024,
      lastAccessMs: 123456,
      totalLength: 4096,
      clientId: 'ANDROID_VR 1.65.10',
      networkSig: 'wifi-home',
    );
    final decoded = AudioCacheEntryMeta.fromJson(
      Map<String, dynamic>.from(meta.toJson()),
    );
    expect(decoded, isNotNull);
    expect(decoded!.networkSig, 'wifi-home');
    expect(decoded.clientId, 'ANDROID_VR 1.65.10');
  });

  test(
      'AudioProxyServer recovers from mid-stream 403 by re-resolving at cursor',
      () async {
    final prefix = Uint8List.fromList(List<int>.generate(16, (i) => i));
    final rest = Uint8List.fromList(List<int>.generate(16, (i) => 16 + i));
    await cache.putPrefix(
      videoId: 'vid403',
      bytes: prefix,
      contentType: 'audio/mp4',
      totalLength: 32,
      clientId: 'VISIONOS 1.02',
      networkSig: 'mobile-5g',
    );

    final seenRanges = <String>[];
    var calls = 0;
    final mockClient = MockClient.streaming((req, _) async {
      calls++;
      seenRanges.add(req.headers['Range'] ?? '');
      if (calls == 1) {
        return http.StreamedResponse(const Stream.empty(), 403);
      }
      return http.StreamedResponse(
        Stream.value(rest),
        206,
        contentLength: rest.length,
        headers: {'content-range': 'bytes 16-31/32'},
      );
    });

    var refreshCount = 0;
    final proxy = AudioProxyServer(
      cache: cache,
      client: mockClient,
      ownsClient: false,
      networkSignatureProvider: () async => 'mobile-5g',
      onMidStreamRefusal: (videoId, failedClientId) async {
        refreshCount++;
        expect(videoId, 'vid403');
        expect(failedClientId, 'VISIONOS 1.02');
        return const ProxyRefreshedRoute(
          url: 'https://rr2---sn-test.googlevideo.com/fallback-stream',
          clientId: 'explode',
          totalLength: 32,
        );
      },
    );

    try {
      final uri = await proxy.registerAndUrl(
        videoId: 'vid403',
        upstreamUrl: 'https://rr1---sn-test.googlevideo.com/primary-stream',
        clientId: 'VISIONOS 1.02',
        totalLength: 32,
      );
      final res = await http.get(uri);
      expect(res.statusCode, 200);
      expect(res.bodyBytes, [...prefix, ...rest]);
      expect(refreshCount, 1);
      // Both attempts must ask for the exact byte offset immediately after the prefix.
      expect(seenRanges, ['bytes=16-31', 'bytes=16-31']);
    } finally {
      await proxy.dispose();
    }
  });

  test(
      'AudioProxyServer skips cached prefix when network signature changed',
      () async {
    final staleWifiPrefix = Uint8List.fromList(List<int>.filled(16, 99));
    final freshMobileFull = Uint8List.fromList(List<int>.generate(32, (i) => i));
    await cache.putPrefix(
      videoId: 'vidnet',
      bytes: staleWifiPrefix,
      contentType: 'audio/mp4',
      totalLength: 32,
      networkSig: 'wifi-old',
    );

    String? firstRange;
    final mockClient = MockClient.streaming((req, _) async {
      firstRange ??= req.headers['Range'];
      return http.StreamedResponse(
        Stream.value(freshMobileFull),
        206,
        contentLength: freshMobileFull.length,
        headers: {'content-range': 'bytes 0-31/32'},
      );
    });

    final proxy = AudioProxyServer(
      cache: cache,
      client: mockClient,
      ownsClient: false,
      networkSignatureProvider: () async => 'mobile-new',
    );

    try {
      final uri = await proxy.registerAndUrl(
        videoId: 'vidnet',
        upstreamUrl: 'https://rr1---sn-test.googlevideo.com/fresh-stream',
        clientId: 'ANDROID_VR 1.65.10',
        totalLength: 32,
      );
      final res = await http.get(uri);
      expect(res.statusCode, 200);
      expect(firstRange, 'bytes=0-31');
      expect(res.bodyBytes, freshMobileFull);
    } finally {
      await proxy.dispose();
    }
  });
}
