import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ember/services/client_health.dart';
import 'package:ember/services/error_log_service.dart';

void main() {
  late Directory tempDir;
  late File logFile;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('ember_errlog_');
    logFile = File('${tempDir.path}${Platform.pathSeparator}error_log.txt');
    ErrorLogService.instance.setFileForTest(logFile);
    ErrorLogService.instance.setClockForTest(null);
  });

  tearDown(() async {
    ErrorLogService.instance.setFileForTest(null);
    ErrorLogService.instance.setClockForTest(null);
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('sanitize strips URLs, cookies, tokens, and long blobs', () {
    const raw =
        'GET https://rr1---sn.googlevideo.com/videoplayback?expire=123 '
        'cookie=SID=secret123; Authorization: Bearer myTokenVal '
        '{"sapisid":"shortSecret1","access_token":"shortTok2"} '
        'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
    final clean = ErrorLogService.sanitize(raw);
    expect(clean, isNot(contains('googlevideo.com')));
    expect(clean, isNot(contains('secret123')));
    expect(clean, isNot(contains('myTokenVal')));
    expect(clean, isNot(contains('shortSecret1')));
    expect(clean, isNot(contains('shortTok2')));
    expect(clean, contains('[url]'));
    expect(clean, contains('[redacted]'));
  });

  test('classifyStep labels DNS, connect, timeout, HTTP, and status errors', () {
    expect(
      ErrorLogService.classifyStep(const SocketException('Failed host lookup: youtube.com')),
      'DNS',
    );
    expect(
      ErrorLogService.classifyStep(const SocketException('Network is unreachable')),
      'connect',
    );
    expect(
      ErrorLogService.classifyStep(TimeoutException('probe timed out')),
      'timeout',
    );
    expect(
      ErrorLogService.classifyStep(Exception('upstream returned 403')),
      'HTTP 403',
    );
    expect(
      ErrorLogService.classifyStep(Exception('LOGIN_REQUIRED')),
      'LOGIN_REQUIRED',
    );
    expect(
      ErrorLogService.classifyStep(Exception('UNPLAYABLE')),
      'UNPLAYABLE',
    );
  });

  test('recordPlaybackFailure writes structured entry and dedupes within window', () async {
    var now = DateTime.utc(2026, 12, 21, 13, 0, 0);
    ErrorLogService.instance.setClockForTest(() => now);

    await ErrorLogService.instance.recordPlaybackFailure(
      videoId: 'vid123',
      route: 'VISIONOS 1.02',
      step: 'HTTP 403',
      network: 'mobile',
      retryCount: 2,
      detail: 'url=https://rr1.googlevideo.com/secret cookie=SID=abc',
    );
    // Duplicate 3s later should be skipped.
    now = now.add(const Duration(seconds: 3));
    await ErrorLogService.instance.recordPlaybackFailure(
      videoId: 'vid123',
      route: 'VISIONOS 1.02',
      step: 'HTTP 403',
      network: 'mobile',
      retryCount: 2,
      detail: 'url=https://rr1.googlevideo.com/secret cookie=SID=abc',
    );
    var lines = (await ErrorLogService.instance.readAll())
        .trim()
        .split('\n')
        .where((l) => l.isNotEmpty)
        .toList();
    expect(lines.length, 1);
    expect(lines.single, contains('video=vid123'));
    expect(lines.single, contains('route=VISIONOS 1.02'));
    expect(lines.single, contains('step=HTTP 403'));
    expect(lines.single, contains('net=mobile'));
    expect(lines.single, contains('retry=2'));
    expect(lines.single, isNot(contains('googlevideo.com')));
    expect(lines.single, isNot(contains('SID=abc')));

    // After dedupe window expires (11s later), entry is recorded again.
    now = now.add(const Duration(seconds: 11));
    await ErrorLogService.instance.recordPlaybackFailure(
      videoId: 'vid123',
      route: 'VISIONOS 1.02',
      step: 'HTTP 403',
      network: 'mobile',
      retryCount: 2,
      detail: 'url=https://rr1.googlevideo.com/secret cookie=SID=abc',
    );
    lines = (await ErrorLogService.instance.readAll())
        .trim()
        .split('\n')
        .where((l) => l.isNotEmpty)
        .toList();
    expect(lines.length, 2);
  });

  test('validator probe rejection writes to ErrorLogService without URL', () async {
    final mock = MockClient((_) async => http.Response('forbidden', 403));
    final ok = await StreamUrlValidator.validate(
      'https://rr2.googlevideo.com/videoplayback?sig=TOPSECRET',
      clientId: 'ANDROID_VR 1.60',
      client: mock,
    );
    expect(ok, isFalse);
    // Allow unawaited log write to settle.
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final content = await ErrorLogService.instance.readAll();
    expect(content, contains('route=ANDROID_VR 1.60'));
    expect(content, contains('step=probe'));
    expect(content, contains('HTTP 403'));
    expect(content, isNot(contains('TOPSECRET')));
    expect(content, isNot(contains('googlevideo.com')));
  });

  test('caps log file size at ErrorLogService.maxBytes', () async {
    final big = 'word ' * 400; // ~2000 bytes, not a single token blob
    for (var i = 0; i < 90; i++) {
      await ErrorLogService.instance.record(
        source: 'test',
        error: Exception('entry_$i $big'),
      );
    }
    final size = await logFile.length();
    expect(size, lessThanOrEqualTo(ErrorLogService.maxBytes));
    final content = await ErrorLogService.instance.readAll();
    expect(content, contains('entry_89'));
    expect(content, isNot(contains('entry_0 ')));
  });
}
