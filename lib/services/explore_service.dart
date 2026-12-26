// services/explore_service.dart
//
// Live Explore data layer with defensive parsing, stale-while-revalidate Hive
// disk caching keyed by section + region, rotating subsets, and sanitized
// error logging (never logs URLs, cookies, or tokens).

import 'dart:convert';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/material.dart';
import 'package:hive/hive.dart';

import 'error_log_service.dart';
import 'yt_music_service.dart';

/// A single mood or genre category returned by `FEmusic_moods_and_genres`.
class ExploreMoodCategory {
  final String title;
  final String browseId;
  final String params;
  final int colorValue;

  const ExploreMoodCategory({
    required this.title,
    required this.browseId,
    required this.params,
    required this.colorValue,
  });

  Color get color =>
      colorValue != 0 ? Color(colorValue) : ExploreService.stableColorFor(title);

  Map<String, dynamic> toJson() => {
        'title': title,
        'browseId': browseId,
        'params': params,
        'colorValue': colorValue,
      };

  factory ExploreMoodCategory.fromJson(Map<String, dynamic> json) =>
      ExploreMoodCategory(
        title: (json['title'] ?? '').toString(),
        browseId: (json['browseId'] ?? '').toString(),
        params: (json['params'] ?? '').toString(),
        colorValue: (json['colorValue'] as num?)?.toInt() ?? 0,
      );
}

/// A named group of moods/genres as returned by the source (e.g.
/// "Moods & moments", "Genres").
class ExploreMoodGroup {
  final String title;
  final List<ExploreMoodCategory> items;

  const ExploreMoodGroup({
    required this.title,
    required this.items,
  });

  Map<String, dynamic> toJson() => {
        'title': title,
        'items': items.map((e) => e.toJson()).toList(),
      };

  factory ExploreMoodGroup.fromJson(Map<String, dynamic> json) =>
      ExploreMoodGroup(
        title: (json['title'] ?? '').toString(),
        items: (json['items'] as List? ?? const [])
            .whereType<Map>()
            .map((e) =>
                ExploreMoodCategory.fromJson(Map<String, dynamic>.from(e)))
            .where((e) => e.title.isNotEmpty)
            .toList(),
      );
}

/// One real playlist returned inside a mood/genre category page.
class ExploreMoodPlaylist {
  final String playlistId;
  final String title;
  final String subtitle;
  final String thumbnail;

  const ExploreMoodPlaylist({
    required this.playlistId,
    required this.title,
    required this.subtitle,
    required this.thumbnail,
  });
}

class ExploreMoodPlaylistsPage {
  final String? title;
  final String? banner;
  final List<ExploreMoodPlaylist> playlists;
  final String? continuation;

  const ExploreMoodPlaylistsPage({
    this.title,
    this.banner,
    required this.playlists,
    this.continuation,
  });
}

/// One trending artist row from `FEmusic_charts`.
class ExploreChartArtist {
  final String name;
  final String browseId;
  final String subtitle;
  final String thumbnail;

  const ExploreChartArtist({
    required this.name,
    required this.browseId,
    required this.subtitle,
    required this.thumbnail,
  });

  Map<String, dynamic> toJson() => {
        'name': name,
        'browseId': browseId,
        'subtitle': subtitle,
        'thumbnail': thumbnail,
      };

  factory ExploreChartArtist.fromJson(Map<String, dynamic> json) =>
      ExploreChartArtist(
        name: (json['name'] ?? '').toString(),
        browseId: (json['browseId'] ?? '').toString(),
        subtitle: (json['subtitle'] ?? '').toString(),
        thumbnail: (json['thumbnail'] ?? '').toString(),
      );
}

/// Serializable chart song/video item.
class ExploreChartTrack {
  final String videoId;
  final String title;
  final String artist;
  final String thumbnail;
  final String duration;

  const ExploreChartTrack({
    required this.videoId,
    required this.title,
    required this.artist,
    required this.thumbnail,
    this.duration = '',
  });

  Map<String, dynamic> toJson() => {
        'videoId': videoId,
        'title': title,
        'artist': artist,
        'thumbnail': thumbnail,
        'duration': duration,
      };

  factory ExploreChartTrack.fromJson(Map<String, dynamic> json) =>
      ExploreChartTrack(
        videoId: (json['videoId'] ?? '').toString(),
        title: (json['title'] ?? '').toString(),
        artist: (json['artist'] ?? '').toString(),
        thumbnail: (json['thumbnail'] ?? '').toString(),
        duration: (json['duration'] ?? '').toString(),
      );
}

class ExploreChartsData {
  final String regionCode;
  final String regionLabel;
  final List<ExploreChartTrack> songs;
  final List<ExploreChartTrack> videos;
  final List<ExploreChartArtist> artists;

  const ExploreChartsData({
    required this.regionCode,
    required this.regionLabel,
    required this.songs,
    required this.videos,
    required this.artists,
  });

  bool get isEmpty => songs.isEmpty && videos.isEmpty && artists.isEmpty;

  Map<String, dynamic> toJson() => {
        'regionCode': regionCode,
        'regionLabel': regionLabel,
        'songs': songs.map((e) => e.toJson()).toList(),
        'videos': videos.map((e) => e.toJson()).toList(),
        'artists': artists.map((e) => e.toJson()).toList(),
      };

  factory ExploreChartsData.fromJson(Map<String, dynamic> json) =>
      ExploreChartsData(
        regionCode: (json['regionCode'] ?? 'ZZ').toString(),
        regionLabel: (json['regionLabel'] ?? 'Global').toString(),
        songs: (json['songs'] as List? ?? const [])
            .whereType<Map>()
            .map((e) => ExploreChartTrack.fromJson(Map<String, dynamic>.from(e)))
            .where((e) => e.videoId.isNotEmpty && e.title.isNotEmpty)
            .toList(),
        videos: (json['videos'] as List? ?? const [])
            .whereType<Map>()
            .map((e) => ExploreChartTrack.fromJson(Map<String, dynamic>.from(e)))
            .where((e) => e.videoId.isNotEmpty && e.title.isNotEmpty)
            .toList(),
        artists: (json['artists'] as List? ?? const [])
            .whereType<Map>()
            .map((e) =>
                ExploreChartArtist.fromJson(Map<String, dynamic>.from(e)))
            .where((e) => e.name.isNotEmpty)
            .toList(),
      );
}

/// Real new album or single release from `FEmusic_new_releases`.
class ExploreReleaseItem {
  final String browseId;
  final String title;
  final String artist;
  final String type; // e.g. 'Album', 'Single', 'EP'
  final String date; // e.g. '2026' or 'Dec 2026'
  final String thumbnail;

  const ExploreReleaseItem({
    required this.browseId,
    required this.title,
    required this.artist,
    required this.type,
    required this.date,
    required this.thumbnail,
  });

  int get parsedYear {
    final m = RegExp(r'\b(19|20)\d{2}\b').firstMatch(date);
    return m != null ? (int.tryParse(m.group(0)!) ?? 0) : 0;
  }

  Map<String, dynamic> toJson() => {
        'browseId': browseId,
        'title': title,
        'artist': artist,
        'type': type,
        'date': date,
        'thumbnail': thumbnail,
      };

  factory ExploreReleaseItem.fromJson(Map<String, dynamic> json) =>
      ExploreReleaseItem(
        browseId: (json['browseId'] ?? '').toString(),
        title: (json['title'] ?? '').toString(),
        artist: (json['artist'] ?? '').toString(),
        type: (json['type'] ?? '').toString(),
        date: (json['date'] ?? '').toString(),
        thumbnail: (json['thumbnail'] ?? '').toString(),
      );
}

/// Result wrapper carrying freshness metadata for stale-while-revalidate UI.
class ExploreCacheResult<T> {
  final T data;
  final bool fromCache;
  final bool isStale;
  final bool showingSavedFallback;

  const ExploreCacheResult({
    required this.data,
    required this.fromCache,
    required this.isStale,
    this.showingSavedFallback = false,
  });
}

class ExploreService {
  static const Duration chartsTtl = Duration(minutes: 30);
  static const Duration newReleasesTtl = Duration(minutes: 30);
  static const Duration moodsTtl = Duration(hours: 6);
  static const Duration refreshOnOpenAge = Duration(minutes: 15);

  static const String _moodsKey = 'explore_moods_v2';
  static String _chartsKey(String region) => 'explore_charts_v2_$region';
  static String _releasesKey(String region) => 'explore_releases_v2_$region';

  /// Derives a calm, deterministic dark-friendly accent color from a category name.
  static Color stableColorFor(String name) {
    var hash = 0;
    for (final code in name.toLowerCase().codeUnits) {
      hash = ((hash * 31) + code) & 0x7fffffff;
    }
    final hue = (hash % 360).toDouble();
    return HSLColor.fromAHSL(1.0, hue, 0.34, 0.28).toColor();
  }

  /// Resolves a 2-letter uppercase region code from device locale, falling
  /// back to `'ZZ'` (Global).
  static String resolveRegionCode({String? override}) {
    final raw = (override ?? PlatformDispatcher.instance.locale.countryCode ?? '')
        .trim()
        .toUpperCase();
    if (RegExp(r'^[A-Z]{2}$').hasMatch(raw)) return raw;
    return 'ZZ';
  }

  static String regionDisplayName(String code) {
    if (code == 'ZZ' || code.isEmpty) return 'Global';
    const names = {
      'IN': 'India',
      'US': 'United States',
      'GB': 'United Kingdom',
      'CA': 'Canada',
      'AU': 'Australia',
      'DE': 'Germany',
      'FR': 'France',
      'JP': 'Japan',
      'KR': 'South Korea',
      'BR': 'Brazil',
      'MX': 'Mexico',
      'ES': 'Spain',
      'IT': 'Italy',
      'NL': 'Netherlands',
      'SE': 'Sweden',
      'SG': 'Singapore',
      'ID': 'Indonesia',
      'PH': 'Philippines',
    };
    return names[code] ?? code;
  }

  /// Returns a deterministic rotated slice of [items] of at most [count] items.
  /// Same `seed` returns the same subset (stable within a session); a new
  /// `seed` (e.g. next screen open / refresh) yields a different subset.
  static List<T> rotateSubset<T>(
    List<T> items, {
    required int count,
    required int seed,
  }) {
    if (items.length <= count || count <= 0) return List<T>.from(items);
    final start = seed.abs() % items.length;
    final out = <T>[];
    for (var i = 0; i < count; i++) {
      out.add(items[(start + i) % items.length]);
    }
    return out;
  }

  // ── Cache helpers (testable with injected Box or time) ──────────────────

  static ({T? data, DateTime? savedAt}) readCache<T>(
    String key,
    T? Function(dynamic json) decode, {
    Box? box,
  }) {
    try {
      final b = box ?? Hive.box('AppPrefs');
      final raw = b.get(key);
      if (raw is! String || raw.isEmpty) return (data: null, savedAt: null);
      final map = jsonDecode(raw);
      if (map is! Map) return (data: null, savedAt: null);
      final ts = map['savedAtMs'] as int?;
      final savedAt =
          ts != null ? DateTime.fromMillisecondsSinceEpoch(ts) : null;
      final data = decode(map['data']);
      return (data: data, savedAt: savedAt);
    } catch (_) {
      return (data: null, savedAt: null);
    }
  }

  static Future<void> writeCache(
    String key,
    dynamic jsonData, {
    Box? box,
    DateTime? now,
  }) async {
    try {
      final b = box ?? Hive.box('AppPrefs');
      final ts = (now ?? DateTime.now()).millisecondsSinceEpoch;
      await b.put(key, jsonEncode({'savedAtMs': ts, 'data': jsonData}));
    } catch (_) {}
  }

  static bool isExpired(
    DateTime? savedAt,
    Duration ttl, {
    DateTime? now,
  }) {
    if (savedAt == null) return true;
    final ref = now ?? DateTime.now();
    return ref.difference(savedAt) >= ttl;
  }

  // ── Live loaders with stale-while-revalidate ────────────────────────────

  static Future<ExploreCacheResult<List<ExploreMoodGroup>>> loadMoodGroups({
    bool forceRefresh = false,
    bool disableCache = false,
  }) async {
    final cached = disableCache
        ? (data: null, savedAt: null)
        : readCache<List<ExploreMoodGroup>>(
            _moodsKey,
            (j) => (j is List)
                ? j
                    .whereType<Map>()
                    .map((e) => ExploreMoodGroup.fromJson(
                        Map<String, dynamic>.from(e)))
                    .where((g) => g.items.isNotEmpty)
                    .toList()
                : null,
          );

    if (!forceRefresh &&
        cached.data != null &&
        cached.data!.isNotEmpty &&
        !isExpired(cached.savedAt, refreshOnOpenAge)) {
      return ExploreCacheResult(
        data: cached.data!,
        fromCache: true,
        isStale: false,
      );
    }

    try {
      final body = await YtMusicService.postBrowsePublic(
        const {'browseId': 'FEmusic_moods_and_genres'},
      );
      final parsed = body != null ? parseMoodsGrouped(body) : const <ExploreMoodGroup>[];
      if (parsed.isNotEmpty) {
        if (!disableCache) {
          await writeCache(_moodsKey, parsed.map((e) => e.toJson()).toList());
        }
        return ExploreCacheResult(
          data: parsed,
          fromCache: false,
          isStale: false,
        );
      }
      if (body != null) {
        await ErrorLogService.instance.record(
          source: 'explore',
          error: 'moods_and_genres returned no parseable groups',
        );
      }
    } catch (e) {
      await ErrorLogService.instance.record(source: 'explore', error: e);
    }

    if (cached.data != null && cached.data!.isNotEmpty) {
      return ExploreCacheResult(
        data: cached.data!,
        fromCache: true,
        isStale: true,
        showingSavedFallback: true,
      );
    }
    return const ExploreCacheResult(
      data: [],
      fromCache: false,
      isStale: true,
    );
  }

  static Future<ExploreCacheResult<ExploreChartsData>> loadCharts({
    String? regionOverride,
    bool forceRefresh = false,
    bool disableCache = false,
  }) async {
    final region = resolveRegionCode(override: regionOverride);
    final key = _chartsKey(region);
    final cached = disableCache
        ? (data: null, savedAt: null)
        : readCache<ExploreChartsData>(
            key,
            (j) => (j is Map)
                ? ExploreChartsData.fromJson(Map<String, dynamic>.from(j))
                : null,
          );

    if (!forceRefresh &&
        cached.data != null &&
        !cached.data!.isEmpty &&
        !isExpired(cached.savedAt, refreshOnOpenAge)) {
      return ExploreCacheResult(
        data: cached.data!,
        fromCache: true,
        isStale: false,
      );
    }

    try {
      // Request device region first; fall back to Global ('ZZ') if empty.
      var effectiveRegion = region;
      var body = await YtMusicService.postBrowsePublic(
        {
          'browseId': 'FEmusic_charts',
          'formData': {
            'selectedValues': [region],
          },
        },
        glOverride: region == 'ZZ' ? 'US' : region,
      );
      var parsed = body != null
          ? parseCharts(body, regionCode: effectiveRegion)
          : ExploreChartsData(
              regionCode: effectiveRegion,
              regionLabel: regionDisplayName(effectiveRegion),
              songs: const [],
              videos: const [],
              artists: const [],
            );

      if (parsed.isEmpty && region != 'ZZ') {
        effectiveRegion = 'ZZ';
        body = await YtMusicService.postBrowsePublic(
          const {
            'browseId': 'FEmusic_charts',
            'formData': {
              'selectedValues': ['ZZ'],
            },
          },
          glOverride: 'US',
        );
        if (body != null) {
          parsed = parseCharts(body, regionCode: 'ZZ');
        }
      }

      if (!parsed.isEmpty) {
        if (!disableCache) {
          await writeCache(key, parsed.toJson());
        }
        return ExploreCacheResult(
          data: parsed,
          fromCache: false,
          isStale: false,
        );
      }
      if (body != null) {
        await ErrorLogService.instance.record(
          source: 'explore',
          error: 'charts returned no parseable items for region=$region',
        );
      }
    } catch (e) {
      await ErrorLogService.instance.record(source: 'explore', error: e);
    }

    if (cached.data != null && !cached.data!.isEmpty) {
      return ExploreCacheResult(
        data: cached.data!,
        fromCache: true,
        isStale: true,
        showingSavedFallback: true,
      );
    }
    return ExploreCacheResult(
      data: ExploreChartsData(
        regionCode: region,
        regionLabel: regionDisplayName(region),
        songs: const [],
        videos: const [],
        artists: const [],
      ),
      fromCache: false,
      isStale: true,
    );
  }

  static Future<ExploreCacheResult<List<ExploreReleaseItem>>> loadNewReleases({
    String? regionOverride,
    bool forceRefresh = false,
    bool disableCache = false,
  }) async {
    final region = resolveRegionCode(override: regionOverride);
    final key = _releasesKey(region);
    final cached = disableCache
        ? (data: null, savedAt: null)
        : readCache<List<ExploreReleaseItem>>(
            key,
            (j) => (j is List)
                ? j
                    .whereType<Map>()
                    .map((e) => ExploreReleaseItem.fromJson(
                        Map<String, dynamic>.from(e)))
                    .where((e) => e.browseId.isNotEmpty && e.title.isNotEmpty)
                    .toList()
                : null,
          );

    if (!forceRefresh &&
        cached.data != null &&
        cached.data!.isNotEmpty &&
        !isExpired(cached.savedAt, refreshOnOpenAge)) {
      return ExploreCacheResult(
        data: cached.data!,
        fromCache: true,
        isStale: false,
      );
    }

    try {
      var body = await YtMusicService.postBrowsePublic(
        const {'browseId': 'FEmusic_new_releases'},
        glOverride: region == 'ZZ' ? 'US' : region,
      );
      var parsed = body != null ? parseNewReleases(body) : const <ExploreReleaseItem>[];
      if (parsed.isEmpty) {
        body = await YtMusicService.postBrowsePublic(
          const {'browseId': 'FEmusic_new_releases_albums'},
          glOverride: region == 'ZZ' ? 'US' : region,
        );
        if (body != null) parsed = parseNewReleases(body);
      }
      if (parsed.isNotEmpty) {
        if (!disableCache) {
          await writeCache(key, parsed.map((e) => e.toJson()).toList());
        }
        return ExploreCacheResult(
          data: parsed,
          fromCache: false,
          isStale: false,
        );
      }
      if (body != null) {
        await ErrorLogService.instance.record(
          source: 'explore',
          error: 'new_releases returned no parseable items',
        );
      }
    } catch (e) {
      await ErrorLogService.instance.record(source: 'explore', error: e);
    }

    if (cached.data != null && cached.data!.isNotEmpty) {
      return ExploreCacheResult(
        data: cached.data!,
        fromCache: true,
        isStale: true,
        showingSavedFallback: true,
      );
    }
    return const ExploreCacheResult(
      data: [],
      fromCache: false,
      isStale: true,
    );
  }

  static Future<ExploreMoodPlaylistsPage> loadMoodPlaylists(
    ExploreMoodCategory category, {
    String? continuation,
  }) async {
    final extra = continuation != null && continuation.isNotEmpty
        ? <String, dynamic>{'continuation': continuation}
        : <String, dynamic>{
            'browseId': category.browseId,
            if (category.params.isNotEmpty) 'params': category.params,
          };
    final body = await YtMusicService.postBrowsePublic(extra);
    if (body == null) {
      return const ExploreMoodPlaylistsPage(playlists: []);
    }
    return parseMoodPlaylistsPage(body);
  }

  // ── Pure defensive parsers ──────────────────────────────────────────────

  static String _runsText(dynamic obj) {
    if (obj is! Map) return '';
    final runs = obj['runs'];
    if (runs is! List) return '';
    return runs
        .whereType<Map>()
        .map((r) => (r['text'] ?? '').toString())
        .join()
        .trim();
  }

  static String _largestThumb(dynamic thumbObj) {
    if (thumbObj is! Map) return '';
    final list = thumbObj['musicThumbnailRenderer']?['thumbnail']?['thumbnails'] ??
        thumbObj['croppedSquareThumbnailRenderer']?['thumbnail']?['thumbnails'] ??
        thumbObj['thumbnail']?['thumbnails'];
    if (list is! List || list.isEmpty) return '';
    var best = '';
    var bestW = -1;
    for (final t in list) {
      if (t is! Map) continue;
      final url = (t['url'] ?? '').toString();
      if (url.isEmpty) continue;
      final w = (t['width'] as num?)?.toInt() ?? 0;
      if (w >= bestW) {
        bestW = w;
        best = url;
      }
    }
    return best;
  }

  static void _collect(dynamic node, String key, List<dynamic> out) {
    if (node is Map) {
      if (node.containsKey(key)) out.add(node[key]);
      for (final v in node.values) {
        _collect(v, key, out);
      }
    } else if (node is List) {
      for (final v in node) {
        _collect(v, key, out);
      }
    }
  }

  /// Parses EVERY mood/genre group returned by `FEmusic_moods_and_genres`.
  static List<ExploreMoodGroup> parseMoodsGrouped(dynamic data) {
    if (data is! Map) return const [];
    final tabs = data['contents']?['singleColumnBrowseResultsRenderer']?['tabs'];
    if (tabs is! List || tabs.isEmpty || tabs.first is! Map) return const [];
    final sections =
        tabs.first['tabRenderer']?['content']?['sectionListRenderer']?['contents'];
    if (sections is! List) return const [];

    final groups = <ExploreMoodGroup>[];
    for (final sec in sections) {
      if (sec is! Map) continue;
      final grid = sec['gridRenderer'];
      if (grid is! Map) continue;
      final groupTitle =
          _runsText(grid['header']?['gridHeaderRenderer']?['title']).trim();
      final rawItems = grid['items'];
      if (rawItems is! List) continue;

      final items = <ExploreMoodCategory>[];
      final seen = <String>{};
      for (final raw in rawItems) {
        if (raw is! Map) continue;
        final btn = raw['musicNavigationButtonRenderer'];
        if (btn is! Map) continue;
        final title = _runsText(btn['buttonText']).trim();
        if (title.isEmpty || !seen.add(title.toLowerCase())) continue;
        final ep = btn['clickCommand']?['browseEndpoint'];
        if (ep is! Map) continue;
        final browseId = (ep['browseId'] ?? '').toString().trim();
        final params = (ep['params'] ?? '').toString().trim();
        if (browseId.isEmpty) continue;
        final stripe = (btn['solid']?['leftStripeColor'] as num?)?.toInt() ?? 0;
        items.add(ExploreMoodCategory(
          title: title,
          browseId: browseId,
          params: params,
          colorValue: stripe != 0 ? stripe : stableColorFor(title).toARGB32(),
        ));
      }

      if (items.isNotEmpty) {
        groups.add(ExploreMoodGroup(
          title: groupTitle.isEmpty ? 'Categories' : groupTitle,
          items: items,
        ));
      }
    }
    return groups;
  }

  /// Parses paginated playlists from `FEmusic_moods_and_genres_category`.
  static ExploreMoodPlaylistsPage parseMoodPlaylistsPage(dynamic data) {
    if (data is! Map) return const ExploreMoodPlaylistsPage(playlists: []);

    final headerTitle =
        _runsText(data['header']?['musicHeaderRenderer']?['title']).trim();
    String? banner;
    String? continuation;

    final tabs = data['contents']?['singleColumnBrowseResultsRenderer']?['tabs'];
    dynamic slr;
    if (tabs is List && tabs.isNotEmpty && tabs.first is Map) {
      slr = tabs.first['tabRenderer']?['content']?['sectionListRenderer'];
    }
    slr ??= data['continuationContents']?['sectionListContinuation'];
    if (slr is Map) {
      final conts = slr['continuations'];
      if (conts is List && conts.isNotEmpty) {
        continuation = conts.first?['nextContinuationData']?['continuation']
            as String?;
      }
    }

    final playlists = <ExploreMoodPlaylist>[];
    final seen = <String>{};
    final twoRows = <dynamic>[];
    _collect(slr ?? data, 'musicTwoRowItemRenderer', twoRows);
    for (final raw in twoRows) {
      if (raw is! Map) continue;
      final ep = raw['navigationEndpoint']?['browseEndpoint'];
      final bid = (ep?['browseId'] ?? '').toString().trim();
      if (bid.isEmpty ||
          !(bid.startsWith('VL') ||
              bid.startsWith('PL') ||
              bid.startsWith('RDCLAK') ||
              bid.startsWith('MPREb_'))) {
        continue;
      }
      if (!seen.add(bid)) continue;
      final title = _runsText(raw['title']).trim();
      if (title.isEmpty) continue;
      final subtitle = _runsText(raw['subtitle']).trim();
      final thumb = _largestThumb(raw['thumbnailRenderer']);
      if (thumb.isNotEmpty) banner ??= thumb;
      playlists.add(ExploreMoodPlaylist(
        playlistId: bid,
        title: title,
        subtitle: subtitle,
        thumbnail: thumb,
      ));
    }

    return ExploreMoodPlaylistsPage(
      title: headerTitle.isEmpty ? null : headerTitle,
      banner: banner,
      playlists: playlists,
      continuation: continuation,
    );
  }

  /// Parses ranked songs, videos, and artists from `FEmusic_charts`.
  static ExploreChartsData parseCharts(
    dynamic data, {
    required String regionCode,
  }) {
    final songs = <ExploreChartTrack>[];
    final videos = <ExploreChartTrack>[];
    final artists = <ExploreChartArtist>[];
    final seenSongs = <String>{};
    final seenVideos = <String>{};
    final seenArtists = <String>{};

    if (data is! Map) {
      return ExploreChartsData(
        regionCode: regionCode,
        regionLabel: regionDisplayName(regionCode),
        songs: songs,
        videos: videos,
        artists: artists,
      );
    }

    final tabs = data['contents']?['singleColumnBrowseResultsRenderer']?['tabs'];
    dynamic sections;
    if (tabs is List && tabs.isNotEmpty && tabs.first is Map) {
      final firstTab = tabs.first as Map;
      sections = firstTab['tabRenderer']?['content']?['sectionListRenderer']
          ?['contents'];
    }
    if (sections is! List) {
      return ExploreChartsData(
        regionCode: regionCode,
        regionLabel: regionDisplayName(regionCode),
        songs: songs,
        videos: videos,
        artists: artists,
      );
    }

    for (final sec in sections) {
      if (sec is! Map) continue;
      final shelf =
          sec['musicCarouselShelfRenderer'] ?? sec['musicShelfRenderer'];
      if (shelf is! Map) continue;
      final header = _runsText(
        shelf['header']?['musicCarouselShelfBasicHeaderRenderer']?['title'] ??
            shelf['title'],
      ).toLowerCase();

      final isArtistShelf = header.contains('artist');
      final isVideoShelf = header.contains('video');

      final listRows = <dynamic>[];
      _collect(shelf, 'musicResponsiveListItemRenderer', listRows);

      if (isArtistShelf) {
        for (final r in listRows) {
          if (r is! Map) continue;
          final flex = r['flexColumns'];
          if (flex is! List || flex.isEmpty) continue;
          final name = _runsText(
            flex[0]?['musicResponsiveListItemFlexColumnRenderer']?['text'],
          ).trim();
          if (name.isEmpty || !seenArtists.add(name.toLowerCase())) continue;
          final bid = (r['navigationEndpoint']?['browseEndpoint']?['browseId'] ??
                  '')
              .toString();
          final sub = flex.length > 1
              ? _runsText(
                  flex[1]?['musicResponsiveListItemFlexColumnRenderer']?['text'],
                ).trim()
              : '';
          artists.add(ExploreChartArtist(
            name: name,
            browseId: bid,
            subtitle: sub,
            thumbnail: _largestThumb(r['thumbnail']),
          ));
        }
        continue;
      }

      for (final r in listRows) {
        if (r is! Map) continue;
        final vid = (r['playlistItemData']?['videoId'] as String?) ??
            (r['overlay']?['musicItemThumbnailOverlayRenderer']?['content']
                    ?['musicPlayButtonRenderer']?['playNavigationEndpoint']
                ?['watchEndpoint']?['videoId'] as String?) ??
            (r['navigationEndpoint']?['watchEndpoint']?['videoId'] as String?) ??
            '';
        if (vid.isEmpty) continue;
        final flex = r['flexColumns'];
        if (flex is! List || flex.isEmpty) continue;
        final title = _runsText(
          flex[0]?['musicResponsiveListItemFlexColumnRenderer']?['text'],
        ).trim();
        if (title.isEmpty) continue;

        var artist = '';
        var duration = '';
        if (flex.length > 1) {
          final subRuns =
              flex[1]?['musicResponsiveListItemFlexColumnRenderer']?['text']
                  ?['runs'];
          if (subRuns is List) {
            final parts = <String>[];
            for (final run in subRuns) {
              if (run is! Map) continue;
              final txt = (run['text'] ?? '').toString().trim();
              if (txt.isEmpty || txt == '•' || txt == '·') continue;
              if (RegExp(r'^\d+:\d{2}(:\d{2})?$').hasMatch(txt)) {
                duration = txt;
              } else if (!YtMusicService.isNonArtistLabel(txt)) {
                parts.add(txt);
              }
            }
            if (parts.isNotEmpty) {
              artist = YtMusicService.cleanArtistLabel(parts.first);
            }
          }
        }
        final item = ExploreChartTrack(
          videoId: vid,
          title: title,
          artist: artist,
          thumbnail: _largestThumb(r['thumbnail']),
          duration: duration,
        );
        if (isVideoShelf) {
          if (seenVideos.add(vid)) videos.add(item);
        } else {
          if (seenSongs.add(vid)) songs.add(item);
        }
      }

      // Some regional chart shelves use musicTwoRowItemRenderer for videos.
      if (isVideoShelf && videos.isEmpty) {
        final twoRows = <dynamic>[];
        _collect(shelf, 'musicTwoRowItemRenderer', twoRows);
        for (final r in twoRows) {
          if (r is! Map) continue;
          final vid =
              (r['navigationEndpoint']?['watchEndpoint']?['videoId'] ?? '')
                  .toString();
          if (vid.isEmpty || !seenVideos.add(vid)) continue;
          final title = _runsText(r['title']).trim();
          if (title.isEmpty) continue;
          final sub = _runsText(r['subtitle']).trim();
          videos.add(ExploreChartTrack(
            videoId: vid,
            title: title,
            artist: YtMusicService.cleanArtistLabel(sub),
            thumbnail: _largestThumb(r['thumbnailRenderer']),
          ));
        }
      }
    }

    return ExploreChartsData(
      regionCode: regionCode,
      regionLabel: regionDisplayName(regionCode),
      songs: songs,
      videos: videos,
      artists: artists,
    );
  }

  /// Parses albums & singles from `FEmusic_new_releases`, newest first.
  static List<ExploreReleaseItem> parseNewReleases(dynamic data) {
    if (data is! Map) return const [];
    final twoRows = <dynamic>[];
    _collect(data, 'musicTwoRowItemRenderer', twoRows);

    final items = <ExploreReleaseItem>[];
    final seen = <String>{};
    for (final r in twoRows) {
      if (r is! Map) continue;
      final ep = r['navigationEndpoint']?['browseEndpoint'];
      final bid = (ep?['browseId'] ?? '').toString().trim();
      if (bid.isEmpty || !bid.startsWith('MPREb_')) continue;
      if (!seen.add(bid)) continue;

      final title = _runsText(r['title']).trim();
      if (title.isEmpty) continue;
      final subRuns = r['subtitle']?['runs'];
      var type = '';
      var artist = '';
      var date = '';
      if (subRuns is List) {
        for (final run in subRuns) {
          if (run is! Map) continue;
          final txt = (run['text'] ?? '').toString().trim();
          if (txt.isEmpty || txt == '•' || txt == '·') continue;
          final lower = txt.toLowerCase();
          if (lower == 'album' || lower == 'single' || lower == 'ep') {
            type = txt;
          } else if (RegExp(r'\b(19|20)\d{2}\b').hasMatch(txt)) {
            date = txt;
          } else if (artist.isEmpty && !YtMusicService.isNonArtistLabel(txt)) {
            artist = YtMusicService.cleanArtistLabel(txt);
          }
        }
      }

      items.add(ExploreReleaseItem(
        browseId: bid,
        title: title,
        artist: artist,
        type: type,
        date: date,
        thumbnail: _largestThumb(r['thumbnailRenderer']),
      ));
    }

    items.sort((a, b) => b.parsedYear.compareTo(a.parsedYear));
    return items;
  }
}
