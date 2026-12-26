import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ember/controllers/update_controller.dart';
import 'package:ember/models/github_release.dart';
import 'package:ember/services/apk_download_service.dart';
import 'package:ember/services/update_service.dart';

void main() {
  group('GitHubRelease.fromLatestJson', () {
    test('parses a complete valid manifest', () {
      final rel = GitHubRelease.fromLatestJson({
        'versionName': '1.1.1',
        'versionCode': 10101,
        'apkUrl':
            'https://github.com/patelkevin/Ember/releases/download/v1.1.1/ember-1.1.1-arm64-v8a.apk',
        'sha256':
            'AABBCCDD00112233445566778899AABBCCDDEEFF00112233445566778899AABB',
        'size': 22334455,
        'minVersionCode': 10000,
        'releaseNotes': 'Bug fixes and smoother playback.',
        'publishedAt': '2026-12-24T12:00:00Z',
      });

      expect(rel.version, '1.1.1');
      expect(rel.tagName, 'v1.1.1');
      expect(rel.versionCode, 10101);
      expect(rel.minVersionCode, 10000);
      expect(rel.body, 'Bug fixes and smoother playback.');
      expect(rel.publishedAt, isNotNull);
      expect(rel.apkAsset, isNotNull);
      expect(rel.apkAsset!.name, 'ember-1.1.1-arm64-v8a.apk');
      expect(
        rel.apkAsset!.sha256,
        'aabbccdd00112233445566778899aabbccddeeff00112233445566778899aabb',
      );
      expect(rel.apkAsset!.size, 22334455);
    });

    test('uses patelkevin/Ember and strict HTTPS GitHub hosts', () {
      expect(UpdateService.owner, 'patelkevin');
      expect(UpdateService.repo, 'Ember');
      expect(
        UpdateService.manifestUrl,
        'https://raw.githubusercontent.com/patelkevin/Ember/main/latest.json',
      );
      expect(
        UpdateService.isAllowedUrl(Uri.parse('https://github.com/a/b')),
        isTrue,
      );
      expect(
        UpdateService.isAllowedUrl(
            Uri.parse('https://raw.githubusercontent.com/a/b')),
        isTrue,
      );
      expect(
        UpdateService.isAllowedUrl(
            Uri.parse('https://objects.githubusercontent.com/a/b')),
        isTrue,
      );
      expect(
        UpdateService.isAllowedUrl(
            Uri.parse('https://release-assets.githubusercontent.com/a/b')),
        isTrue,
      );
      expect(
        UpdateService.isAllowedUrl(Uri.parse('http://github.com/a/b')),
        isFalse,
      );
      expect(
        UpdateService.isAllowedUrl(Uri.parse('https://evil.example.com/a.apk')),
        isFalse,
      );
    });

    test('rejects missing versionName, invalid versionCode, HTTP, and non-GitHub hosts', () {
      expect(
        () => GitHubRelease.fromLatestJson({
          'versionCode': 10101,
          'apkUrl': 'https://github.com/patelkevin/Ember/a.apk',
        }),
        throwsFormatException,
      );
      expect(
        () => GitHubRelease.fromLatestJson({
          'versionName': '1.1.1',
          'versionCode': 0,
          'apkUrl': 'https://github.com/patelkevin/Ember/a.apk',
        }),
        throwsFormatException,
      );
      expect(
        () => GitHubRelease.fromLatestJson({
          'versionName': '1.1.1',
          'versionCode': 10101,
          'apkUrl': 'http://github.com/patelkevin/Ember/a.apk',
        }),
        throwsFormatException,
      );
      expect(
        () => GitHubRelease.fromLatestJson({
          'versionName': '1.1.1',
          'versionCode': 10101,
          'apkUrl': 'https://evil.example.com/ember.apk',
          'sha256':
              'aabbccdd00112233445566778899aabbccddeeff00112233445566778899aabb',
        }),
        throwsFormatException,
      );
      expect(
        () => GitHubRelease.fromLatestJson({
          'versionName': '1.1.1',
          'versionCode': 10101,
          'apkUrl': 'https://github.com/patelkevin/Ember/a.apk',
          'sha256': 'tooshort',
        }),
        throwsFormatException,
      );
    });
  });

  group('UpdateService.fetchLatest', () {
    test('returns parsed release on 200', () async {
      final client = MockClient((_) async => http.Response(
            jsonEncode({
              'versionName': '1.2.0',
              'versionCode': 10200,
              'apkUrl':
                  'https://github.com/patelkevin/Ember/releases/download/v1.2.0/ember-1.2.0.apk',
              'sha256':
                  'deadbeef00112233445566778899aabbccddeeff00112233445566778899aabb',
              'size': 1234,
              'releaseNotes': 'Hello',
            }),
            200,
          ));
      final rel = await UpdateService.fetchLatest(
        client: client,
        overrideManifestUrl: Uri.parse(
          'https://raw.githubusercontent.com/patelkevin/Ember/main/latest.json',
        ),
      );
      expect(rel, isNotNull);
      expect(rel!.version, '1.2.0');
      expect(rel.versionCode, 10200);
    });

    test('throws UpdateException on bad JSON', () async {
      final client = MockClient((_) async => http.Response('{not-json', 200));
      await expectLater(
        UpdateService.fetchLatest(
          client: client,
          overrideManifestUrl: Uri.parse(
            'https://raw.githubusercontent.com/patelkevin/Ember/main/latest.json',
          ),
        ),
        throwsA(isA<UpdateException>()),
      );
    });

    test('throws UpdateException on 429 rate limit', () async {
      final client = MockClient((_) async => http.Response('rate limited', 429));
      await expectLater(
        UpdateService.fetchLatest(
          client: client,
          overrideManifestUrl: Uri.parse(
            'https://raw.githubusercontent.com/patelkevin/Ember/main/latest.json',
          ),
        ),
        throwsA(isA<UpdateException>()),
      );
    });
  });

  group('Version & ignore checks', () {
    const rel = GitHubRelease(
      tagName: 'v1.1.1',
      version: '1.1.1',
      versionCode: 10101,
      body: '',
      publishedAt: null,
      assets: [],
    );

    test('prefers versionCode when available', () {
      expect(
        UpdateService.isUpdateNewer(
          rel,
          currentVersion: '1.1.1',
          currentVersionCode: 10100,
        ),
        isTrue,
      );
      expect(
        UpdateService.isUpdateNewer(
          rel,
          currentVersion: '1.1.0',
          currentVersionCode: 10101,
        ),
        isFalse,
      );
    });

    test('falls back to semver when versionCode is missing', () {
      const legacy = GitHubRelease(
        tagName: 'v1.2.0',
        version: '1.2.0',
        body: '',
        publishedAt: null,
        assets: [],
      );
      expect(
        UpdateService.isUpdateNewer(
          legacy,
          currentVersion: '1.1.0',
          currentVersionCode: 10100,
        ),
        isTrue,
      );
    });

    test('respects ignored versionCode and semver', () {
      expect(
        UpdateService.isVersionIgnored(rel, ignoredVersionCode: 10101),
        isTrue,
      );
      expect(
        UpdateService.isVersionIgnored(rel, ignoredVersionCode: 10100),
        isFalse,
      );
      expect(
        UpdateService.isVersionIgnored(rel, ignoredVersion: '1.1.1'),
        isTrue,
      );
      expect(
        UpdateService.isVersionIgnored(rel, ignoredVersion: '1.1.0'),
        isFalse,
      );
    });

    test('12-hour startup throttle behaves accurately', () {
      final now = DateTime.utc(2026, 12, 24, 12, 0);
      expect(UpdateController.shouldAutoCheck(null, now: now), isTrue);
      expect(
        UpdateController.shouldAutoCheck(
          now.subtract(const Duration(hours: 11, minutes: 59)).millisecondsSinceEpoch,
          now: now,
        ),
        isFalse,
      );
      expect(
        UpdateController.shouldAutoCheck(
          now.subtract(const Duration(hours: 12)).millisecondsSinceEpoch,
          now: now,
        ),
        isTrue,
      );
    });
  });

  group('ApkDownloadService', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('ember_updater_test_');
    });

    tearDown(() async {
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    test('downloads and verifies matching SHA-256 and size', () async {
      final payload = utf8.encode('fake-apk-bytes-1234567890');
      final digest = sha256.convert(payload).toString();
      final client = MockClient.streaming((req, _) async {
        return http.StreamedResponse(
          Stream.value(payload),
          200,
          contentLength: payload.length,
        );
      });

      final path = await ApkDownloadService.download(
        'https://github.com/patelkevin/Ember/releases/download/v1.1.1/app.apk',
        fileName: 'app.apk',
        expectedSha256: digest.toUpperCase(),
        expectedSize: payload.length,
        targetDirectory: tempDir,
        client: client,
      );
      expect(await File(path).readAsBytes(), payload);
    });

    test('follows GitHub asset redirect to objects.githubusercontent.com', () async {
      final payload = utf8.encode('redirected-apk-bytes');
      final digest = sha256.convert(payload).toString();
      var calls = 0;
      final client = MockClient.streaming((req, _) async {
        calls++;
        if (calls == 1) {
          return http.StreamedResponse(
            const Stream.empty(),
            302,
            headers: {
              'location':
                  'https://objects.githubusercontent.com/release/app.apk?sig=ok',
            },
          );
        }
        return http.StreamedResponse(
          Stream.value(payload),
          200,
          contentLength: payload.length,
        );
      });

      final path = await ApkDownloadService.download(
        'https://github.com/patelkevin/Ember/releases/download/v1.1.1/app.apk',
        fileName: 'app.apk',
        expectedSha256: digest,
        expectedSize: payload.length,
        targetDirectory: tempDir,
        client: client,
      );
      expect(calls, 2);
      expect(await File(path).readAsBytes(), payload);
    });

    test('refuses redirect to disallowed host', () async {
      final client = MockClient.streaming((req, _) async {
        return http.StreamedResponse(
          const Stream.empty(),
          302,
          headers: {'location': 'https://evil.example.com/malware.apk'},
        );
      });

      await expectLater(
        ApkDownloadService.download(
          'https://github.com/patelkevin/Ember/releases/download/v1.1.1/app.apk',
          fileName: 'app.apk',
          targetDirectory: tempDir,
          client: client,
        ),
        throwsA(isA<UpdateException>()),
      );
    });

    test('rejects SHA-256 mismatch and deletes partial file', () async {
      final payload = utf8.encode('corrupted-bytes');
      final client = MockClient.streaming((req, _) async {
        return http.StreamedResponse(
          Stream.value(payload),
          200,
          contentLength: payload.length,
        );
      });

      await expectLater(
        ApkDownloadService.download(
          'https://github.com/patelkevin/Ember/releases/download/v1.1.1/app.apk',
          fileName: 'app.apk',
          expectedSha256: '0' * 64,
          targetDirectory: tempDir,
          client: client,
        ),
        throwsA(isA<UpdateException>()),
      );
      expect(await File('${tempDir.path}/app.apk.part').exists(), isFalse);
      expect(await File('${tempDir.path}/app.apk').exists(), isFalse);
    });

    test('resumes via HTTP 206 Range header', () async {
      final full = utf8.encode('0123456789ABCDEF');
      final firstHalf = full.sublist(0, 6);
      final secondHalf = full.sublist(6);
      await File('${tempDir.path}/app.apk.part').writeAsBytes(firstHalf);

      String? sentRange;
      final client = MockClient.streaming((req, _) async {
        sentRange = req.headers['Range'];
        return http.StreamedResponse(
          Stream.value(secondHalf),
          206,
          contentLength: secondHalf.length,
          headers: {'content-range': 'bytes 6-15/${full.length}'},
        );
      });

      final path = await ApkDownloadService.download(
        'https://github.com/patelkevin/Ember/releases/download/v1.1.1/app.apk',
        fileName: 'app.apk',
        expectedSize: full.length,
        expectedSha256: sha256.convert(full).toString(),
        targetDirectory: tempDir,
        client: client,
      );
      expect(sentRange, 'bytes=6-');
      expect(await File(path).readAsBytes(), full);
    });

    test('restarts cleanly when server ignores Range and returns 200', () async {
      final full = utf8.encode('FRESH_CONTENT_1234');
      await File('${tempDir.path}/app.apk.part').writeAsBytes(utf8.encode('STALE'));

      final client = MockClient.streaming((req, _) async {
        return http.StreamedResponse(
          Stream.value(full),
          200,
          contentLength: full.length,
        );
      });

      final path = await ApkDownloadService.download(
        'https://github.com/patelkevin/Ember/releases/download/v1.1.1/app.apk',
        fileName: 'app.apk',
        expectedSize: full.length,
        expectedSha256: sha256.convert(full).toString(),
        targetDirectory: tempDir,
        client: client,
      );
      expect(await File(path).readAsBytes(), full);
    });
  });
}
