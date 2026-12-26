import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:ember/services/audio_proxy_server.dart';
import 'package:ember/services/audio_stream_cache.dart';

void main() {
  test('AudioProxyServer bounds routes and disposes cleanly', () async {
    final tempDir = await Directory.systemTemp.createTemp('ember_proxy_evict_');
    final cache = AudioStreamCache(rootDir: tempDir);
    final proxy = AudioProxyServer(cache: cache);
    try {
      Uri? firstUri;
      for (var i = 0; i < 30; i++) {
        final uri = await proxy.registerAndUrl(
          videoId: 'vid_$i',
          upstreamUrl: 'https://rr1---sn-test.googlevideo.com/audio_$i',
        );
        firstUri ??= uri;
      }
      expect(proxy.isRunning, isTrue);

      // vid_0 was evicted after 24-route cap, so proxy returns 404.
      final res = await http.get(firstUri!);
      expect(res.statusCode, HttpStatus.notFound);

      await proxy.dispose();
      expect(proxy.isRunning, isFalse);
    } finally {
      await proxy.dispose();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    }
  });
}
