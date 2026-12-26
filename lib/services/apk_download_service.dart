// services/apk_download_service.dart
//
// Resumable, SHA-256-verified APK downloader with progress, cancellation, and
// transient retry backoff. Writes to `<cache>/updates/<fileName>.part` (exposed
// by `res/xml/file_paths.xml` FileProvider), resumes via HTTP Range when the
// server responds with 206 (or restarts cleanly on 200), verifies byte size
// and SHA-256 before renaming to the final APK path, and cleans up stale APKs.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'update_service.dart' show UpdateException, UpdateService;

/// Thrown when the caller cancels the download mid-stream (via `isCancelled`).
class ApkDownloadCancelled implements Exception {
  const ApkDownloadCancelled();
}

class ApkDownloadService {
  static const _maxRetries = 3;
  static const _retryBaseDelay = Duration(seconds: 1);
  static const int maxDownloadBytes = 200 * 1024 * 1024;
  static final RegExp _safeFileNameRe = RegExp(r'^[A-Za-z0-9._-]+\.apk$');
  static final RegExp _sha256Re = RegExp(r'^[0-9a-f]{64}$');

  /// Download [url] to `<cache>/updates/[fileName]` (or [targetDirectory] in
  /// tests), reporting [onProgress] (0..1). Resumes from an existing `.part`
  /// file when the server honors HTTP `Range`.
  ///
  /// When [expectedSha256] is supplied, the finished file's SHA-256 digest must
  /// match (case-insensitive) or the file is deleted and [UpdateException] is
  /// thrown.
  static Future<String> download(
    String url, {
    required String fileName,
    String? expectedSha256,
    int? expectedSize,
    void Function(double progress)? onProgress,
    bool Function()? isCancelled,
    Directory? targetDirectory,
    http.Client? client,
  }) async {
    if (fileName.contains('..') || !_safeFileNameRe.hasMatch(fileName)) {
      throw const UpdateException('Invalid update file name.');
    }
    if (expectedSize != null && expectedSize > maxDownloadBytes) {
      throw const UpdateException('Update file exceeds the maximum allowed size.');
    }
    final dir = targetDirectory ?? await _updatesDir();
    if (!dir.existsSync()) dir.createSync(recursive: true);

    final file = File('${dir.path}/$fileName');
    final part = File('${dir.path}/$fileName.part');

    // Clean any unrelated old APKs so cache stays small.
    // Compare basenames so path-separator differences on Windows never delete
    // the active `.part` file.
    final partName = '$fileName.part';
    if (dir.existsSync()) {
      for (final entity in dir.listSync()) {
        if (entity is! File) continue;
        final name = entity.uri.pathSegments.isNotEmpty
            ? entity.uri.pathSegments.last
            : '';
        if (name != fileName && name != partName) {
          try {
            entity.deleteSync();
          } catch (_) {}
        }
      }
    }

    final ownedClient = client == null;
    final httpClient = client ?? http.Client();
    try {
      var attempt = 0;
      while (true) {
        if (isCancelled?.call() ?? false) {
          throw const ApkDownloadCancelled();
        }
        try {
          await _transfer(
            httpClient,
            url,
            part,
            expectedSize: expectedSize,
            onProgress: onProgress,
            isCancelled: isCancelled,
          );
          break;
        } on ApkDownloadCancelled {
          // Keep `.part` so the user can resume later.
          rethrow;
        } on _TransientDownloadError catch (e) {
          attempt++;
          if (attempt > _maxRetries) {
            throw UpdateException(e.message);
          }
          await Future<void>.delayed(_retryBaseDelay * attempt);
        }
      }

      // Verify size and SHA-256 before moving `.part` into place.
      final error = await verifyFile(
        part,
        expectedSha256: expectedSha256,
        expectedSize: expectedSize,
      );
      if (error != null) {
        if (await part.exists()) await part.delete();
        throw UpdateException(error);
      }

      if (await file.exists()) await file.delete();
      await part.rename(file.path);
      onProgress?.call(1.0);
      return file.path;
    } finally {
      if (ownedClient) httpClient.close();
    }
  }

  static Future<void> _transfer(
    http.Client client,
    String url,
    File part, {
    int? expectedSize,
    void Function(double progress)? onProgress,
    bool Function()? isCancelled,
  }) async {
    var have = await part.exists() ? await part.length() : 0;

    // If `.part` already matches or exceeds expected size, skip download if
    // exact match, else reset so we don't request an invalid Range.
    if (expectedSize != null && expectedSize > 0) {
      if (have == expectedSize) return;
      if (have > expectedSize) {
        await part.delete();
        have = 0;
      }
    }

    var currentUri = Uri.parse(url);
    if (!UpdateService.isAllowedUrl(currentUri)) {
      throw const UpdateException('Download URL must use HTTPS on GitHub.');
    }

    http.StreamedResponse? resp;
    for (var hops = 0; hops < 5; hops++) {
      final req = http.Request('GET', currentUri)..followRedirects = false;
      req.headers['Accept-Encoding'] = 'identity';
      if (have > 0) {
        req.headers['Range'] = 'bytes=$have-';
      }

      try {
        resp = await client.send(req).timeout(const Duration(seconds: 20));
      } on TimeoutException {
        throw const _TransientDownloadError('Download timed out — please retry.');
      } on SocketException {
        throw const _TransientDownloadError('Connection lost — please retry.');
      } on http.ClientException {
        throw const _TransientDownloadError('Network error — please retry.');
      }

      final status = resp.statusCode;
      if (status == 301 ||
          status == 302 ||
          status == 303 ||
          status == 307 ||
          status == 308) {
        final location = resp.headers['location'];
        if (location == null || location.isEmpty) {
          throw const UpdateException('Download redirect missing target URL.');
        }
        final nextUri = currentUri.resolve(location);
        if (!UpdateService.isAllowedUrl(nextUri)) {
          throw const UpdateException(
            'Download redirected to a disallowed host.',
          );
        }
        // Drain the tiny redirect body so the socket can be reused.
        await resp.stream.drain<void>();
        currentUri = nextUri;
        continue;
      }
      break;
    }

    if (resp == null ||
        resp.statusCode == 301 ||
        resp.statusCode == 302 ||
        resp.statusCode == 303 ||
        resp.statusCode == 307 ||
        resp.statusCode == 308) {
      throw const UpdateException('Too many redirects while downloading update.');
    }

    final code = resp.statusCode;
    if (code == 416) {
      // Server says our offset is past EOF: restart cleanly once.
      if (await part.exists()) await part.delete();
      throw const _TransientDownloadError('Restarting download…');
    }
    if (code == 429 || (code >= 500 && code < 600)) {
      throw _TransientDownloadError('Server busy (HTTP $code) — please retry.');
    }
    if (code != 200 && code != 206) {
      throw UpdateException('Download failed (HTTP $code).');
    }

    final resumed = code == 206 && have > 0;
    if (resumed) {
      final rangeHeader = resp.headers['content-range'];
      final start = _parseRangeStart(rangeHeader);
      if (start != have) {
        // Server resumed at the wrong offset — drop `.part` and retry fresh.
        if (await part.exists()) await part.delete();
        throw const _TransientDownloadError(
          'Server resumed from the wrong offset.',
        );
      }
    }

    final totalFromHeader = _parseTotalLength(resp, resumed: resumed, have: have);
    final total = (expectedSize != null && expectedSize > 0)
        ? expectedSize
        : totalFromHeader;
    final byteCap = (expectedSize != null && expectedSize > 0)
        ? (expectedSize < maxDownloadBytes ? expectedSize : maxDownloadBytes)
        : maxDownloadBytes;

    final sink = part.openWrite(
      mode: resumed ? FileMode.append : FileMode.write,
    );
    var received = resumed ? have : 0;
    try {
      await for (final chunk in resp.stream) {
        if (isCancelled?.call() ?? false) {
          throw const ApkDownloadCancelled();
        }
        if (received + chunk.length > byteCap) {
          throw const UpdateException(
            'Downloaded update exceeded the expected size.',
          );
        }
        sink.add(chunk);
        received += chunk.length;
        if (total > 0) {
          onProgress?.call((received / total).clamp(0.0, 1.0));
        }
      }
      await sink.flush();
    } on ApkDownloadCancelled {
      rethrow;
    } on TimeoutException {
      throw const _TransientDownloadError('Download stalled — please retry.');
    } on SocketException {
      throw const _TransientDownloadError('Connection interrupted.');
    } finally {
      try {
        await sink.close();
      } catch (_) {}
    }
  }

  /// Validates [file] against [expectedSize] and [expectedSha256].
  /// Returns `null` when valid, or a user-facing error message on mismatch.
  static Future<String?> verifyFile(
    File file, {
    String? expectedSha256,
    int? expectedSize,
  }) async {
    if (!await file.exists()) {
      return 'Downloaded file is missing.';
    }
    if (expectedSize != null && expectedSize > 0) {
      final actualSize = await file.length();
      if (actualSize != expectedSize) {
        return 'Downloaded update is incomplete ($actualSize of $expectedSize bytes).';
      }
    }
    final normalizedExpected = expectedSha256
        ?.trim()
        .replaceFirst(RegExp(r'^sha256:', caseSensitive: false), '')
        .toLowerCase();
    if (normalizedExpected == null || !_sha256Re.hasMatch(normalizedExpected)) {
      return 'Update manifest is missing a valid SHA-256 checksum.';
    }
    final actual = await computeSha256(file);
    if (actual != normalizedExpected) {
      return 'Downloaded update failed SHA-256 verification.';
    }
    return null;
  }

  /// Computes lowercase hex SHA-256 of [file] using streaming chunks.
  static Future<String> computeSha256(File file) async {
    Digest? result;
    final output = ChunkedConversionSink<Digest>.withCallback(
      (chunks) => result = chunks.single,
    );
    final input = sha256.startChunkedConversion(output);
    await for (final chunk in file.openRead()) {
      input.add(chunk);
    }
    input.close();
    return result!.toString().toLowerCase();
  }

  /// Removes finished APK files (and optionally `.part` files) from
  /// `<cache>/updates/`. Safe to call on app start.
  static Future<void> clearCachedUpdates({
    bool includePartials = false,
    Directory? targetDirectory,
  }) async {
    try {
      final dir = targetDirectory ?? await _updatesDir();
      if (!dir.existsSync()) return;
      for (final entity in dir.listSync()) {
        if (entity is! File) continue;
        if (!includePartials && entity.path.endsWith('.part')) continue;
        try {
          entity.deleteSync();
        } catch (_) {}
      }
    } catch (_) {}
  }

  static Future<Directory> _updatesDir() async {
    final base = await getTemporaryDirectory();
    return Directory('${base.path}/updates');
  }

  static int? _parseRangeStart(String? contentRange) {
    if (contentRange == null) return null;
    final match = RegExp(r'^bytes\s+(\d+)-', caseSensitive: false)
        .firstMatch(contentRange.trim());
    return match == null ? null : int.tryParse(match.group(1)!);
  }

  static int _parseTotalLength(
    http.StreamedResponse resp, {
    required bool resumed,
    required int have,
  }) {
    if (resumed) {
      final range = resp.headers['content-range'];
      final slashIdx = range?.lastIndexOf('/') ?? -1;
      if (range != null && slashIdx >= 0) {
        final total = int.tryParse(range.substring(slashIdx + 1).trim());
        if (total != null && total > 0) return total;
      }
    }
    final len = resp.contentLength ?? 0;
    if (len <= 0) return 0;
    return resumed ? have + len : len;
  }
}

class _TransientDownloadError implements Exception {
  final String message;
  const _TransientDownloadError(this.message);
}
