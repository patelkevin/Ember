// controllers/lyrics_controller.dart
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;

import '../services/yt_music_service.dart';

class LyricLine {
  final Duration timestamp;
  final String text;
  const LyricLine({required this.timestamp, required this.text});
}

class _CachedLyrics {
  final bool hasSynced;
  final List<LyricLine> lines;
  final String plain;
  const _CachedLyrics({required this.hasSynced, required this.lines, required this.plain});
}

class LyricsController extends GetxController {
  final isLoading    = false.obs;
  final isAvailable  = false.obs;
  final isOpen       = false.obs;
  final hasSynced    = false.obs;
  final activeIndex  = (-1).obs;
  final parsedLyrics = <LyricLine>[].obs;
  final plainLyrics  = ''.obs;
  final dominantColor = const Color(0xFF1C1A2E).obs;
  /// Per-track manual sync offset in milliseconds (positive = advance lyrics,
  /// negative = delay lyrics). Persisted per videoId in Hive `AppPrefs`.
  final syncOffsetMs = 0.obs;

  /// Lyrics display mode (synced lyrics only). false = full scrolling list,
  /// true = "focus" view showing only the current line (with faint neighbours).
  /// Persisted so the user's choice survives restarts.
  final focusMode = false.obs;

  final Map<String, _CachedLyrics> _lyricsCache = {};
  final Map<String, Color>         _colorCache  = {};

  String?  _currentTrackId;
  Timer?   _throttleTimer;
  Duration _lastPosition = Duration.zero;

  @override
  void onInit() {
    super.onInit();
    focusMode.value =
        Hive.box('AppPrefs').get('lyricsFocusMode', defaultValue: false);
  }

  void toggleFocusMode() {
    focusMode.value = !focusMode.value;
    Hive.box('AppPrefs').put('lyricsFocusMode', focusMode.value);
  }

  @override
  void onClose() {
    _throttleTimer?.cancel();
    super.onClose();
  }

  Future<void> fetchLyrics({
    required String trackId,
    required String title,
    required String artist,
    String? thumbnailUrl,
    Duration? duration,
  }) async {
    if (trackId == _currentTrackId) return;
    _currentTrackId = trackId;

    isAvailable.value  = false;
    hasSynced.value    = false;
    activeIndex.value  = -1;
    parsedLyrics.clear();
    plainLyrics.value  = '';
    _lastPosition      = Duration.zero;
    syncOffsetMs.value = _loadOffset(trackId);

    if (_colorCache.containsKey(trackId)) {
      dominantColor.value = _colorCache[trackId]!;
    } else {
      dominantColor.value = const Color(0xFF1C1A2E);
      if (thumbnailUrl != null && thumbnailUrl.isNotEmpty) {
        _extractColor(trackId, thumbnailUrl);
      }
    }

    if (_lyricsCache.containsKey(trackId)) {
      _applyCache(_lyricsCache[trackId]!);
      return;
    }

    isLoading.value = true;
    try {
      // YouTube titles/artists are noisy ("Song (Official Video)", "A, B, C",
      // "Artist - Topic"). lrclib matches near-exactly, so a raw query almost
      // always returns []. Clean the inputs, then try progressively fuzzier
      // strategies until one yields lyrics.
      final cleanTitle = _cleanTitle(title);
      final cleanArtist = _cleanArtist(artist);

      final strategies = <Map<String, String>>[
        if (cleanTitle.isNotEmpty && cleanArtist.isNotEmpty)
          {'track_name': cleanTitle, 'artist_name': cleanArtist},
        if (cleanTitle.isNotEmpty && cleanArtist.isNotEmpty)
          {'q': '$cleanTitle $cleanArtist'},
        if (cleanTitle.isNotEmpty) {'q': cleanTitle},
      ];

      // First try exact match via lrclib /api/get when duration is known.
      if (cleanTitle.isNotEmpty &&
          cleanArtist.isNotEmpty &&
          duration != null &&
          duration.inSeconds > 0) {
        try {
          final getUri = Uri.parse('https://lrclib.net/api/get').replace(
            queryParameters: {
              'track_name': cleanTitle,
              'artist_name': cleanArtist,
              'duration': duration.inSeconds.toString(),
            },
          );
          final getRes =
              await http.get(getUri).timeout(const Duration(seconds: 6));
          if (trackId != _currentTrackId) return;
          if (getRes.statusCode == 200) {
            final map = json.decode(getRes.body);
            if (map is Map<String, dynamic>) {
              final parsed = _parseBestResult(
                [map],
                targetDuration: duration,
                targetTitle: cleanTitle,
              );
              if (parsed.hasSynced && parsed.lines.isNotEmpty) {
                _lyricsCache[trackId] = parsed;
                _applyCache(parsed);
                return;
              }
            }
          }
        } catch (_) {}
      }

      for (final params in strategies) {
        final uri =
            Uri.parse('https://lrclib.net/api/search').replace(queryParameters: params);
        final res = await http.get(uri).timeout(const Duration(seconds: 10));
        if (trackId != _currentTrackId) return; // user moved on
        if (res.statusCode != 200) continue;

        final List data = json.decode(res.body) as List;
        final parsed = _parseBestResult(
          data,
          targetDuration: duration,
          targetTitle: cleanTitle,
        );
        if (parsed.lines.isNotEmpty || parsed.plain.isNotEmpty) {
          _lyricsCache[trackId] = parsed;
          _applyCache(parsed);
          return;
        }
      }

      // lrclib had nothing — fall back to YouTube Music (plain, unsynced;
      // source: Musixmatch). Covers regional tracks lrclib lacks.
      final ytmPlain = await YtMusicService.lyrics(trackId);
      if (trackId != _currentTrackId) return; // user moved on
      if (ytmPlain.isNotEmpty) {
        final fallback =
            _CachedLyrics(hasSynced: false, lines: const [], plain: ytmPlain);
        _lyricsCache[trackId] = fallback;
        _applyCache(fallback);
        return;
      }

      // Nothing anywhere — cache the miss so we don't refetch.
      const empty = _CachedLyrics(hasSynced: false, lines: [], plain: '');
      _lyricsCache[trackId] = empty;
      _applyCache(empty);
    } catch (_) {
    } finally {
      if (trackId == _currentTrackId) isLoading.value = false;
    }
  }

  /// Strips YouTube cruft from a track title so lrclib can match it.
  static String _cleanTitle(String raw) {
    var t = raw;
    // Remove bracketed segments: (Official Video), [4K], {Lyrics}, etc.
    t = t.replaceAll(RegExp(r'[\(\[\{][^\)\]\}]*[\)\]\}]'), ' ');
    // Remove "feat./ft./featuring ..." up to a separator.
    t = t.replaceAll(
        RegExp(r'\b(feat|ft|featuring)\b.*$', caseSensitive: false), ' ');
    // Remove common promo keywords left outside brackets.
    t = t.replaceAll(
        RegExp(
            r'\b(official\s*(music\s*)?video|official\s*audio|lyric\s*video|lyrics|visuali[sz]er|audio|hd|4k|mv|remaster(ed)?|explicit)\b',
            caseSensitive: false),
        ' ');
    // Drop a trailing "| ..." channel/promo tail.
    t = t.split('|').first;
    return _squish(t);
  }

  /// Reduces a possibly multi-artist / channel string to a primary artist.
  static String _cleanArtist(String raw) {
    var a = raw.split(RegExp(r'[,&/]|feat\.?|ft\.?', caseSensitive: false)).first;
    a = a.replaceAll(RegExp(r'\s*-\s*topic\s*$', caseSensitive: false), ' ');
    a = a.replaceAll(RegExp(r'\bVEVO\b', caseSensitive: false), ' ');
    a = a.replaceAll(RegExp(r'[\(\[\{][^\)\]\}]*[\)\]\}]'), ' ');
    return _squish(a);
  }

  /// Collapses whitespace and trims stray separators.
  static String _squish(String s) =>
      s.replaceAll(RegExp(r'\s+'), ' ').replaceAll(RegExp(r'^[\s\-|]+|[\s\-|]+$'), '').trim();

  void updatePlaybackPosition(Duration position) {
    final jump = (position - _lastPosition).abs();
    _lastPosition = position;
    // Snap immediately on seeks/skips or when the throttle window is idle
    // so lyric lines track the vocal tightly without a 200ms lag.
    if (jump >= const Duration(milliseconds: 1200) ||
        !(_throttleTimer?.isActive ?? false)) {
      _throttleTimer?.cancel();
      _syncIndex(position);
      _throttleTimer = Timer(
        const Duration(milliseconds: 80),
        () => _syncIndex(_lastPosition),
      );
    }
  }

  void openLyrics() => isOpen.value = true;
  void closeLyrics() {
    isOpen.value = false;
  }

  Future<void> _extractColor(String trackId, String url) async {
    try {
      final res = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 5));
      if (trackId != _currentTrackId || res.statusCode != 200) return;
      final bytes = res.bodyBytes;
      if (bytes.length < 100) return;
      int r = 0, g = 0, b = 0, n = 0;
      final step = (bytes.length ~/ 200).clamp(3, 300);
      for (int i = 0; i < bytes.length - 2; i += step) {
        r += bytes[i]; g += bytes[i + 1]; b += bytes[i + 2]; n++;
      }
      if (n == 0) return;
      final color = Color.fromARGB(
        255,
        ((r / n) * 0.25).round().clamp(0, 100),
        ((g / n) * 0.25).round().clamp(0, 100),
        ((b / n) * 0.25).round().clamp(0, 100),
      );
      _colorCache[trackId] = color;
      if (trackId == _currentTrackId) dominantColor.value = color;
    } catch (_) {}
  }

  void _applyCache(_CachedLyrics c) {
    hasSynced.value    = c.hasSynced;
    parsedLyrics.assignAll(c.lines);
    plainLyrics.value  = c.plain;
    isAvailable.value  = c.lines.isNotEmpty || c.plain.isNotEmpty;
    _syncIndex(_lastPosition);
  }

  _CachedLyrics _parseBestResult(
    List data, {
    Duration? targetDuration,
    String? targetTitle,
  }) {
    final lowerTarget = (targetTitle ?? '').toLowerCase();
    const variantWords = [
      'slowed',
      'sped up',
      'speed up',
      'nightcore',
      'remix',
      'live',
      'acoustic',
      'karaoke',
      'instrumental',
    ];

    Map<String, dynamic>? best;
    int bestScore = -100000;
    for (final item in data) {
      final map    = Map<String, dynamic>.from(item as Map);
      final plain  = (map['plainLyrics']  as String? ?? '').trim();
      final synced = (map['syncedLyrics'] as String? ?? '').trim();
      if (plain.isEmpty && synced.isEmpty) continue;

      int score = (synced.isNotEmpty ? 12000 : 0) +
          (plain.length.clamp(0, 1500) ~/ 10);

      // Strongly prefer candidates whose duration matches the playing track
      // so we never grab a slowed/extended/radio-edit timestamp set.
      final candDur = (map['duration'] as num?)?.toDouble();
      if (targetDuration != null &&
          targetDuration.inSeconds > 0 &&
          candDur != null &&
          candDur > 0) {
        final diff = (candDur - targetDuration.inMilliseconds / 1000.0).abs();
        if (diff <= 1.5) {
          score += 8000;
        } else if (diff <= 3.5) {
          score += 5000;
        } else if (diff <= 6.0) {
          score += 2000;
        } else if (diff <= 12.0) {
          score -= 2000;
        } else {
          score -= 6000;
        }
      }

      // Penalize mismatched variants (e.g. slowed/remix/live) not in title.
      final candTitle = (map['trackName'] as String? ?? map['name'] as String? ?? '')
          .toLowerCase();
      for (final word in variantWords) {
        if (candTitle.contains(word) && !lowerTarget.contains(word)) {
          score -= 4000;
          break;
        }
      }

      if (score > bestScore) {
        bestScore = score;
        best = map;
      }
    }
    if (best == null) return const _CachedLyrics(hasSynced: false, lines: [], plain: '');
    final syncedRaw = (best['syncedLyrics'] as String? ?? '').trim();
    final plainRaw  = (best['plainLyrics']  as String? ?? '').trim();
    if (syncedRaw.isNotEmpty) {
      final lines = _parseLrc(syncedRaw);
      if (lines.isNotEmpty) {
        return _CachedLyrics(hasSynced: true, lines: lines, plain: plainRaw);
      }
    }
    return _CachedLyrics(hasSynced: false, lines: [], plain: plainRaw);
  }

  int _loadOffset(String trackId) {
    try {
      final raw = Hive.box('AppPrefs').get('lyricOffsets');
      if (raw is Map && raw[trackId] is num) {
        return (raw[trackId] as num).round().clamp(-15000, 15000);
      }
    } catch (_) {}
    return 0;
  }

  void _saveOffset(String trackId, int ms) {
    try {
      final box = Hive.box('AppPrefs');
      final existing = box.get('lyricOffsets');
      final map = existing is Map
          ? Map<String, int>.from(
              existing.map((k, v) => MapEntry('$k', (v as num).round())),
            )
          : <String, int>{};
      if (ms == 0) {
        map.remove(trackId);
      } else {
        map[trackId] = ms;
      }
      box.put('lyricOffsets', map);
    } catch (_) {}
  }

  void nudgeOffset(int deltaMs) {
    final next = (syncOffsetMs.value + deltaMs).clamp(-15000, 15000);
    syncOffsetMs.value = next;
    final id = _currentTrackId;
    if (id != null) _saveOffset(id, next);
    _syncIndex(_lastPosition);
  }

  void resetOffset() {
    syncOffsetMs.value = 0;
    final id = _currentTrackId;
    if (id != null) _saveOffset(id, 0);
    _syncIndex(_lastPosition);
  }

  List<LyricLine> _parseLrc(String raw) {
    final lines = <LyricLine>[];
    final offsetRe = RegExp(r'^\[offset:\s*([+-]?\d+)\s*\]', caseSensitive: false);
    final tsRe = RegExp(r'\[(\d+):(\d+)(?:[.:](\d+))?\]');
    int offsetMs = 0;

    final rows = raw.split('\n');
    for (final row in rows) {
      final trimmed = row.trim();
      final om = offsetRe.firstMatch(trimmed);
      if (om != null) {
        offsetMs = int.tryParse(om.group(1) ?? '') ?? 0;
      }
    }

    for (final row in rows) {
      final trimmed = row.trim();
      final matches = tsRe.allMatches(trimmed).toList();
      if (matches.isEmpty) continue;
      // Support multi-timestamp rows like [00:12.00][01:45.00]Chorus line.
      final text = trimmed.substring(matches.last.end).trim();
      if (text.isEmpty) continue;
      for (final m in matches) {
        final mm = int.tryParse(m.group(1) ?? '') ?? 0;
        final ss = int.tryParse(m.group(2) ?? '') ?? 0;
        final frac = m.group(3) ?? '0';
        final ms = frac.length <= 2
            ? int.parse(frac) * (frac.length == 1 ? 100 : 10)
            : int.parse(frac.substring(0, 3));
        final rawDur = Duration(minutes: mm, seconds: ss, milliseconds: ms);
        final adjusted = rawDur - Duration(milliseconds: offsetMs);
        lines.add(LyricLine(
          timestamp: adjusted < Duration.zero ? Duration.zero : adjusted,
          text: text,
        ));
      }
    }
    lines.sort((a, b) => a.timestamp.compareTo(b.timestamp));
    return lines;
  }

  void _syncIndex(Duration pos) {
    if (!hasSynced.value || parsedLyrics.isEmpty) return;
    final shifted = pos + Duration(milliseconds: syncOffsetMs.value);
    final effective = shifted < Duration.zero ? Duration.zero : shifted;
    final lines = parsedLyrics;
    int lo = 0, hi = lines.length - 1, result = -1;
    while (lo <= hi) {
      final mid = (lo + hi) ~/ 2;
      if (lines[mid].timestamp <= effective) {
        result = mid;
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    // Only publish the active line. The lyrics view owns the (variable-height)
    // auto-centering via ScrollablePositionedList, keyed off this index — the
    // old fixed-height scroll math here drifted the active line off-centre.
    if (result != activeIndex.value) activeIndex.value = result;
  }
}