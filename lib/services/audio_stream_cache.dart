// services/audio_stream_cache.dart
//
// Disk-backed prefix cache for instant playback starts and zero-wait skips.
//   - Caches the first ~1 MiB of upcoming tracks, keyed by videoId (never by
//     expiring stream URL).
//   - Caps total disk usage at 512 MB with LRU eviction.
//   - Stored under the OS cache directory (and excluded from Android backup).
//   - Never caches local downloads (`file://`).
//   - Never logs URLs, cookies, or tokens.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../util/log.dart';

class AudioCacheEntryMeta {
  const AudioCacheEntryMeta({
    required this.contentType,
    required this.cachedBytes,
    required this.lastAccessMs,
    this.totalLength,
    this.clientId,
    this.networkSig,
  });

  final String contentType;
  final int cachedBytes;
  final int lastAccessMs;
  final int? totalLength;
  final String? clientId;
  final String? networkSig;

  Map<String, Object?> toJson() => {
        'contentType': contentType,
        'cachedBytes': cachedBytes,
        'lastAccessMs': lastAccessMs,
        if (totalLength != null) 'totalLength': totalLength,
        if (clientId != null) 'clientId': clientId,
        if (networkSig != null && networkSig!.isNotEmpty) 'networkSig': networkSig,
      };

  static AudioCacheEntryMeta? fromJson(Map<String, dynamic> json) {
    final contentType = json['contentType'];
    final cachedBytes = json['cachedBytes'];
    final lastAccessMs = json['lastAccessMs'];
    if (contentType is! String || cachedBytes is! int || lastAccessMs is! int) {
      return null;
    }
    return AudioCacheEntryMeta(
      contentType: contentType,
      cachedBytes: cachedBytes,
      lastAccessMs: lastAccessMs,
      totalLength: json['totalLength'] as int?,
      clientId: json['clientId'] as String?,
      networkSig: json['networkSig'] as String?,
    );
  }
}

class AudioStreamCache {
  AudioStreamCache({
    required Directory rootDir,
    this.maxCacheBytes = defaultMaxCacheBytes,
    this.defaultPreloadBytes = defaultPrefixBytes,
    DateTime Function()? clock,
  })  : _rootDir = rootDir,
        _clock = clock ?? DateTime.now;

  static const int defaultPrefixBytes = 1024 * 1024; // 1 MiB
  static const int defaultMaxCacheBytes = 512 * 1024 * 1024; // 512 MB

  final Directory _rootDir;
  final int maxCacheBytes;
  final int defaultPreloadBytes;
  final DateTime Function() _clock;
  final Set<String> _inFlightPreloads = <String>{};

  static AudioStreamCache? _instance;

  static Future<AudioStreamCache> instance() async {
    final existing = _instance;
    if (existing != null) return existing;
    final base = await getTemporaryDirectory();
    final dir = Directory('${base.path}${Platform.pathSeparator}audio_prefix_cache');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final created = AudioStreamCache(rootDir: dir);
    _instance = created;
    return created;
  }

  String _safeKey(String videoId) =>
      videoId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');

  File _dataFile(String videoId) =>
      File('${_rootDir.path}${Platform.pathSeparator}${_safeKey(videoId)}.bin');

  File _metaFile(String videoId) =>
      File('${_rootDir.path}${Platform.pathSeparator}${_safeKey(videoId)}.json');

  Future<AudioCacheEntryMeta?> readMeta(String videoId) async {
    try {
      final f = _metaFile(videoId);
      if (!await f.exists()) return null;
      final decoded = jsonDecode(await f.readAsString());
      if (decoded is! Map<String, dynamic>) return null;
      return AudioCacheEntryMeta.fromJson(decoded);
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeMeta(String videoId, AudioCacheEntryMeta meta) async {
    final f = _metaFile(videoId);
    await f.writeAsString(jsonEncode(meta.toJson()), flush: true);
  }

  /// True when at least 1 byte of [videoId]'s prefix is cached on disk.
  Future<bool> hasPrefix(String videoId) async {
    final meta = await readMeta(videoId);
    if (meta == null || meta.cachedBytes <= 0) return false;
    return _dataFile(videoId).exists();
  }

  /// Read cached bytes in `[start, endInclusive]` (clamped to cached length).
  /// Updates LRU access timestamp on hit.
  Future<Uint8List?> readPrefix(
    String videoId, {
    required int start,
    int? endInclusive,
  }) async {
    final meta = await readMeta(videoId);
    if (meta == null || start < 0 || start >= meta.cachedBytes) return null;
    final dataFile = _dataFile(videoId);
    if (!await dataFile.exists()) return null;
    final lastByte = endInclusive == null
        ? meta.cachedBytes - 1
        : endInclusive.clamp(start, meta.cachedBytes - 1);
    final length = (lastByte - start) + 1;
    final raf = await dataFile.open(mode: FileMode.read);
    try {
      await raf.setPosition(start);
      final bytes = await raf.read(length);
      await _writeMeta(
        videoId,
        AudioCacheEntryMeta(
          contentType: meta.contentType,
          cachedBytes: meta.cachedBytes,
          totalLength: meta.totalLength,
          clientId: meta.clientId,
          networkSig: meta.networkSig,
          lastAccessMs: _clock().millisecondsSinceEpoch,
        ),
      );
      return bytes;
    } finally {
      await raf.close();
    }
  }

  /// Write raw prefix bytes directly (used by preload and unit tests).
  Future<void> putPrefix({
    required String videoId,
    required Uint8List bytes,
    required String contentType,
    int? totalLength,
    String? clientId,
    String? networkSig,
  }) async {
    if (bytes.isEmpty) return;
    if (!await _rootDir.exists()) {
      await _rootDir.create(recursive: true);
    }
    final dataFile = _dataFile(videoId);
    final tmp = File('${dataFile.path}.tmp');
    try {
      await tmp.writeAsBytes(bytes, flush: true);
      if (await dataFile.exists()) {
        await dataFile.delete();
      }
      await tmp.rename(dataFile.path);
      await _writeMeta(
        videoId,
        AudioCacheEntryMeta(
          contentType: contentType,
          cachedBytes: bytes.length,
          totalLength: totalLength,
          clientId: clientId,
          networkSig: networkSig,
          lastAccessMs: _clock().millisecondsSinceEpoch,
        ),
      );
    } on FileSystemException catch (e) {
      logD('cache', 'putPrefix($videoId) storage error (${e.osError?.errorCode})');
      try {
        if (await tmp.exists()) await tmp.delete();
      } catch (_) {}
      return;
    }
    await evictIfNeeded();
  }

  /// Download and cache the first [preloadBytes] (~1 MiB) of [url].
  /// Skips local files, already-cached tracks, and duplicate in-flight loads.
  Future<bool> preloadPrefix({
    required String videoId,
    required String url,
    String? userAgent,
    String? clientId,
    String? networkSig,
    int? totalLength,
    int? preloadBytes,
    http.Client? client,
    bool Function()? isCancelled,
  }) async {
    if (videoId.isEmpty || url.isEmpty || url.startsWith('file://')) {
      return false;
    }
    if (await hasPrefix(videoId)) return true;
    if (!_inFlightPreloads.add(videoId)) return false;

    final targetBytes = preloadBytes ?? defaultPreloadBytes;
    final ownsClient = client == null;
    final httpClient = client ?? http.Client();
    try {
      if (isCancelled?.call() == true) return false;
      final endByte = (totalLength != null && totalLength > 0)
          ? (targetBytes < totalLength ? targetBytes - 1 : totalLength - 1)
          : targetBytes - 1;
      final req = http.Request('GET', Uri.parse(url));
      req.headers['Range'] = 'bytes=0-$endByte';
      if (userAgent != null && userAgent.isNotEmpty) {
        req.headers['User-Agent'] = userAgent;
      }
      final res = await httpClient.send(req).timeout(const Duration(seconds: 6));
      if (res.statusCode != 200 && res.statusCode != 206) {
        final sub = res.stream.listen((_) {});
        unawaited(sub.cancel());
        logD('cache', 'preload($videoId): HTTP ${res.statusCode} — skipped');
        return false;
      }
      final contentRange = res.headers['content-range'];
      int? parsedTotal = totalLength;
      if (contentRange != null) {
        final m = RegExp(r'/(\d+)$').firstMatch(contentRange);
        if (m != null) parsedTotal = int.tryParse(m.group(1)!);
      } else if (res.statusCode == 200 && res.contentLength != null) {
        parsedTotal = res.contentLength;
      }
      final builder = BytesBuilder(copy: false);
      await for (final chunk in res.stream) {
        if (isCancelled?.call() == true) return false;
        builder.add(chunk);
        if (builder.length >= targetBytes) break;
      }
      final data = builder.takeBytes();
      if (data.isEmpty) return false;
      final clipped = data.length > targetBytes
          ? Uint8List.sublistView(data, 0, targetBytes)
          : data;
      await putPrefix(
        videoId: videoId,
        bytes: clipped,
        contentType: res.headers['content-type'] ?? 'audio/mp4',
        totalLength: parsedTotal,
        clientId: clientId,
        networkSig: networkSig,
      );
      logD('cache', 'preload($videoId): cached ${clipped.length} bytes');
      return true;
    } catch (e) {
      logD('cache', 'preload($videoId): ${e.runtimeType}');
      return false;
    } finally {
      _inFlightPreloads.remove(videoId);
      if (ownsClient) httpClient.close();
    }
  }

  /// Evict least-recently-used entries until total size <= [maxCacheBytes].
  Future<int> evictIfNeeded() async {
    if (!await _rootDir.exists()) return 0;
    final entries = <({String key, int size, int lastAccessMs})>[];
    var total = 0;

    await for (final entity in _rootDir.list()) {
      if (entity is! File || !entity.path.endsWith('.bin')) continue;
      final stat = await entity.stat();
      final name = entity.uri.pathSegments.last;
      final key = name.substring(0, name.length - 4);
      final meta = await readMeta(key);
      final access = meta?.lastAccessMs ?? stat.modified.millisecondsSinceEpoch;
      entries.add((key: key, size: stat.size, lastAccessMs: access));
      total += stat.size;
    }

    if (total <= maxCacheBytes) return 0;
    entries.sort((a, b) => a.lastAccessMs.compareTo(b.lastAccessMs));
    var evicted = 0;
    for (final e in entries) {
      if (total <= maxCacheBytes) break;
      final bin = File('${_rootDir.path}${Platform.pathSeparator}${e.key}.bin');
      final meta = File('${_rootDir.path}${Platform.pathSeparator}${e.key}.json');
      if (await bin.exists()) await bin.delete();
      if (await meta.exists()) await meta.delete();
      total -= e.size;
      evicted++;
    }
    return evicted;
  }

  Future<int> totalBytes() async {
    if (!await _rootDir.exists()) return 0;
    var total = 0;
    await for (final entity in _rootDir.list()) {
      if (entity is File && entity.path.endsWith('.bin')) {
        total += (await entity.stat()).size;
      }
    }
    return total;
  }

  Future<void> clear() async {
    if (!await _rootDir.exists()) return;
    await for (final entity in _rootDir.list()) {
      if (entity is File) {
        try {
          await entity.delete();
        } catch (e) {
          logD('cache', 'clear delete failed (${e.runtimeType})');
        }
      }
    }
    logD('cache', 'cleared audio prefix cache');
  }
}
