// services/artist_service.dart
//
// Fetches real YouTube Music artist pages (hero banner, subscriber count,
// monthly audience, true latest release sorted by year, and top songs shelf)
// using the anonymous WEB_REMIX InnerTube API. Never logs URLs or tokens.

import 'dart:convert';

import 'package:audio_service/audio_service.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:http/http.dart' as http;

import 'thumb_util.dart';
import 'yt_auth_service.dart';

class ArtistRelease {
  final String title;
  final String subtitle; // e.g. "Single · 2026" or "Album · 2025"
  final String thumbnail;
  final String? browseId;
  final int? year;
  final bool isSingle;

  const ArtistRelease({
    required this.title,
    required this.subtitle,
    required this.thumbnail,
    this.browseId,
    this.year,
    this.isSingle = false,
  });
}

class ArtistRelated {
  final String name;
  final String thumbnail;
  final String? browseId;

  const ArtistRelated({
    required this.name,
    required this.thumbnail,
    this.browseId,
  });
}

class ArtistPageData {
  final String name;
  final String? channelId;
  final bool subscribed;
  final String? heroImageUrl;
  final String? subscribers;
  final String? monthlyAudience;
  final String? description;
  final ArtistRelease? latestRelease;
  final List<ArtistRelease> releases;
  final List<ArtistRelated> relatedArtists;
  final List<MediaItem> topSongs;

  const ArtistPageData({
    required this.name,
    this.channelId,
    this.subscribed = false,
    this.heroImageUrl,
    this.subscribers,
    this.monthlyAudience,
    this.description,
    this.latestRelease,
    this.releases = const [],
    this.relatedArtists = const [],
    this.topSongs = const [],
  });
}

class ArtistService {
  ArtistService._();

  static const _clientVersion = '1.20240101.01.00';
  static const _artistsParams = 'EgWKAQIgAWoMEA4QChADEAQQCRAF';
  static const _ua =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36';

  static final RegExp _yearRe = RegExp(r'\b(19|20)\d{2}\b');

  static final http.Client _client = http.Client();
  static final Map<String, ({ArtistPageData data, DateTime at})> _cache = {};
  static final Map<String, String> _browseIdCache = {};
  static final Map<String, Future<ArtistPageData?>> _inFlight = {};
  static final Map<String, List<void Function(ArtistPageData)>> _partialWaiters =
      {};
  static const Duration _cacheTtl = Duration(minutes: 30);

  /// Synchronously returns a fresh cached artist page if already loaded.
  static ArtistPageData? peekCached(String name) {
    final key = name.trim().toLowerCase();
    if (key.isEmpty) return null;
    final cached = _cache[key];
    if (cached != null && DateTime.now().difference(cached.at) < _cacheTtl) {
      return cached.data;
    }
    return null;
  }

  /// Warms the cache in the background (e.g. when a song starts playing) so
  /// tapping the artist name renders instantaneously on frame 0.
  static void prefetch(String name) {
    final key = name.trim().toLowerCase();
    if (key.isEmpty) return;
    if (peekCached(name) != null || _inFlight.containsKey(key)) return;
    fetchArtist(name);
  }

  static Future<ArtistPageData?> fetchArtist(
    String name, {
    void Function(ArtistPageData partial)? onPartial,
  }) async {
    final query = name.trim();
    if (query.isEmpty) return null;

    final key = query.toLowerCase();
    final cached = _cache[key];
    if (cached != null && DateTime.now().difference(cached.at) < _cacheTtl) {
      return cached.data;
    }

    if (onPartial != null) {
      (_partialWaiters[key] ??= []).add(onPartial);
    }

    final existing = _inFlight[key];
    if (existing != null) {
      return existing;
    }

    final future = _fetchArtistUncached(query, key);
    _inFlight[key] = future;
    try {
      return await future;
    } finally {
      _inFlight.remove(key);
      _partialWaiters.remove(key);
    }
  }

  static Future<ArtistPageData?> _fetchArtistUncached(
    String query,
    String key,
  ) async {
    final browseId = await _findArtistBrowseId(query);
    if (browseId == null || browseId.isEmpty) return null;

    final body = await _postJson(
      'https://music.youtube.com/youtubei/v1/browse?prettyPrint=false',
      {'browseId': browseId},
      authed: true,
    );
    if (body == null) return null;

    final parsed = parseArtistBrowseResponse(
      body,
      fallbackName: query,
      channelId: browseId,
    );
    if (parsed == null) return null;

    // Emit the artist profile + top preview immediately to all listeners so
    // the UI does not wait for the secondary "Show all" playlist request.
    final waiters = _partialWaiters.remove(key);
    if (waiters != null) {
      for (final cb in waiters) {
        cb(parsed);
      }
    }

    // Follow the "Show all" songs playlist endpoint when present so the
    // artist page shows all songs instead of only YouTube Music's 5-song preview.
    final moreEndpoint = _extractAllSongsEndpoint(body);
    ArtistPageData finalPage = parsed;
    if (moreEndpoint != null) {
      final allSongs = await _fetchAllSongs(
        browseId: moreEndpoint.browseId,
        params: moreEndpoint.params,
        fallbackArtist: parsed.name,
      );
      if (allSongs.length > parsed.topSongs.length) {
        finalPage = ArtistPageData(
          name: parsed.name,
          channelId: parsed.channelId,
          subscribed: parsed.subscribed,
          heroImageUrl: parsed.heroImageUrl,
          subscribers: parsed.subscribers,
          monthlyAudience: parsed.monthlyAudience,
          description: parsed.description,
          latestRelease: parsed.latestRelease,
          releases: parsed.releases,
          relatedArtists: parsed.relatedArtists,
          topSongs: allSongs,
        );
      }
    }

    _cache[key] = (data: finalPage, at: DateTime.now());
    return finalPage;
  }

  /// Subscribes or unsubscribes the signed-in YouTube Music account to/from
  /// [channelId]. Returns `true` on success.
  static Future<bool> toggleSubscribe(
    String channelId, {
    required bool subscribe,
  }) async {
    if (!YtAuthService.instance.isSignedIn.value || channelId.isEmpty) {
      return false;
    }
    final endpoint =
        subscribe ? 'subscription/subscribe' : 'subscription/unsubscribe';
    final res = await _postJson(
      'https://music.youtube.com/youtubei/v1/$endpoint?prettyPrint=false',
      {
        'channelIds': [channelId],
      },
      authed: true,
    );
    if (res != null) {
      _cache.clear();
      return true;
    }
    return false;
  }

  static ({String browseId, String? params})? _extractAllSongsEndpoint(
    dynamic body,
  ) {
    if (body is! Map) return null;
    final dynamic contents = body['contents'];
    if (contents is! Map) return null;
    final dynamic scbr = contents['singleColumnBrowseResultsRenderer'];
    if (scbr is! Map) return null;
    final dynamic tabs = scbr['tabs'];
    if (tabs is! List || tabs.isEmpty || tabs[0] is! Map) return null;
    final dynamic sections = tabs[0]['tabRenderer']?['content']
        ?['sectionListRenderer']?['contents'];
    if (sections is! List) return null;
    for (final section in sections) {
      final shelf = section is Map ? section['musicShelfRenderer'] : null;
      if (shelf is! Map) continue;
      final ep = shelf['bottomEndpoint']?['browseEndpoint'];
      if (ep is Map) {
        final bid = (ep['browseId'] ?? '').toString().trim();
        final params = ep['params']?.toString().trim();
        if (bid.isNotEmpty) return (browseId: bid, params: params);
      }
    }
    return null;
  }

  static Future<List<MediaItem>> _fetchAllSongs({
    required String browseId,
    String? params,
    required String fallbackArtist,
  }) async {
    final body = await _postJson(
      'https://music.youtube.com/youtubei/v1/browse?prettyPrint=false',
      {
        'browseId': browseId,
        if (params != null && params.isNotEmpty) 'params': params,
      },
    );
    if (body == null) return const [];

    final items = <MediaItem>[];
    final seen = <String>{};
    void collectRows(dynamic node) {
      if (node is Map) {
        final r = node['musicResponsiveListItemRenderer'];
        if (r is Map) {
          final song = _parseSongItem(r, fallbackArtist);
          if (song != null && seen.add(song.id)) items.add(song);
        }
        for (final v in node.values) {
          collectRows(v);
        }
      } else if (node is List) {
        for (final v in node) {
          collectRows(v);
        }
      }
    }

    collectRows(body);
    return items;
  }

  static Future<String?> _findArtistBrowseId(String query) async {
    final key = query.trim().toLowerCase();
    final cachedId = _browseIdCache[key];
    if (cachedId != null && cachedId.isNotEmpty) return cachedId;

    if (Hive.isBoxOpen('CacheBox')) {
      final persisted = Hive.box('CacheBox').get('artist_bid:$key');
      if (persisted is String && persisted.isNotEmpty) {
        _browseIdCache[key] = persisted;
        return persisted;
      }
    }

    final body = await _postJson(
      'https://music.youtube.com/youtubei/v1/search?prettyPrint=false',
      {'query': query, 'params': _artistsParams},
    );
    if (body == null) return null;
    final id = parseArtistSearchBrowseId(body, query);
    if (id != null && id.isNotEmpty) {
      _browseIdCache[key] = id;
      if (Hive.isBoxOpen('CacheBox')) {
        Hive.box('CacheBox').put('artist_bid:$key', id);
      }
    }
    return id;
  }

  static Future<dynamic> _postJson(
    String endpoint,
    Map<String, dynamic> extra, {
    bool authed = false,
  }) async {
    try {
      final uri = Uri.parse(endpoint);
      final headers = <String, String>{
        'Content-Type': 'application/json',
        'Origin': 'https://music.youtube.com',
        'User-Agent': _ua,
      };
      if (authed && YtAuthService.instance.isSignedIn.value) {
        final auth = YtAuthService.instance.authHeadersFor(uri);
        if (auth != null) headers.addAll(auth);
      }
      final res = await _client
          .post(
            uri,
            headers: headers,
            body: jsonEncode({
              'context': {
                'client': {
                  'clientName': 'WEB_REMIX',
                  'clientVersion': _clientVersion,
                  'hl': 'en',
                  'gl': 'US',
                },
              },
              ...extra,
            }),
          )
          .timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return null;
      return jsonDecode(res.body);
    } catch (_) {
      return null;
    }
  }

  /// Extracts the best matching artist channel `browseId` from a search body.
  static String? parseArtistSearchBrowseId(dynamic body, String query) {
    try {
      final tabs = body?['contents']?['tabbedSearchResultsRenderer']?['tabs'];
      if (tabs is! List || tabs.isEmpty) return null;
      final sections = tabs.first?['tabRenderer']?['content']
          ?['sectionListRenderer']?['contents'];
      if (sections is! List) return null;

      final qLower = query.trim().toLowerCase();
      String? firstId;

      for (final section in sections) {
        final items = section?['musicShelfRenderer']?['contents'];
        if (items is! List) continue;
        for (final item in items) {
          final r = item?['musicResponsiveListItemRenderer'];
          if (r is! Map) continue;
          final browseId =
              r['navigationEndpoint']?['browseEndpoint']?['browseId'] as String?;
          if (browseId == null || !browseId.startsWith('UC')) continue;
          firstId ??= browseId;
          final title = _runsText(
            r['flexColumns']?[0]?['musicResponsiveListItemFlexColumnRenderer']
                ?['text']?['runs'],
          ).trim().toLowerCase();
          if (title == qLower) return browseId;
        }
      }
      return firstId;
    } catch (_) {
      return null;
    }
  }

  /// Strips trailing Wikipedia / Creative Commons attribution lines from
  /// artist descriptions so only the clean bio shows.
  static String? _cleanDescription(String? raw) {
    if (raw == null) return null;
    var text = raw.trim();
    if (text.isEmpty) return null;
    text = text.replaceAll(
      RegExp(r'\s*From Wikipedia[\s\S]*$', caseSensitive: false),
      '',
    );
    text = text.replaceAll(
      RegExp(
        r'\s*Wikipedia[\s\S]*Creative Commons[\s\S]*$',
        caseSensitive: false,
      ),
      '',
    );
    text = text.trim();
    return text.isEmpty ? null : text;
  }

  /// Parses an InnerTube artist `browse` response into [ArtistPageData].
  static ArtistPageData? parseArtistBrowseResponse(
    dynamic body, {
    required String fallbackName,
    String? channelId,
  }) {
    if (body is! Map) return null;
    try {
      final header = body['header']?['musicImmersiveHeaderRenderer'] ??
          body['header']?['musicVisualHeaderRenderer'];
      String name = fallbackName;
      String? resolvedChannelId = channelId;
      bool subscribed = false;
      String? heroUrl;
      String? subscribers;
      String? monthlyAudience;

      if (header is Map) {
        final hTitle = _runsText(header['title']?['runs']).trim();
        if (hTitle.isNotEmpty) name = hTitle;

        heroUrl = _bestThumb(
          header['thumbnail']?['musicThumbnailRenderer']?['thumbnail']
                  ?['thumbnails'] ??
              header['foregroundThumbnail']?['musicThumbnailRenderer']
                  ?['thumbnail']?['thumbnails'],
        );

        final subBtn = header['subscriptionButton']?['subscribeButtonRenderer'];
        if (subBtn is Map) {
          subscribed = subBtn['subscribed'] == true;
          final btnChannel = subBtn['channelId'];
          if (btnChannel is String && btnChannel.isNotEmpty) {
            resolvedChannelId = btnChannel;
          }
          final subText = _runsText(
            subBtn['subscriberCountText']?['runs'] ??
                subBtn['longSubscriberCountText']?['runs'],
          ).trim();
          if (subText.isNotEmpty) {
            subscribers = subText.toLowerCase().contains('subscriber')
                ? subText
                : '$subText subscribers';
          }
        }

        final monthly =
            _runsText(header['monthlyListenerCount']?['runs']).trim();
        if (monthly.isNotEmpty) {
          monthlyAudience = monthly;
        }
      }

      final sections = body['contents']?['singleColumnBrowseResultsRenderer']
              ?['tabs']?[0]?['tabRenderer']?['content']
          ?['sectionListRenderer']?['contents'];

      final releases = <ArtistRelease>[];
      final relatedArtists = <ArtistRelated>[];
      final topSongs = <MediaItem>[];
      String? description = _cleanDescription(
        header is Map ? _runsText(header['description']?['runs']) : null,
      );

      if (sections is List) {
        for (final section in sections) {
          // Top songs shelf
          final songShelf = section?['musicShelfRenderer'];
          if (songShelf is Map && topSongs.isEmpty) {
            final contents = songShelf['contents'];
            if (contents is List) {
              for (final entry in contents) {
                final item = entry?['musicResponsiveListItemRenderer'];
                if (item is! Map) continue;
                final parsedSong = _parseSongItem(item, name);
                if (parsedSong != null) topSongs.add(parsedSong);
              }
            }
          }

          // About / Description shelf
          final descShelf = section?['musicDescriptionShelfRenderer'];
          if (descShelf is Map && description == null) {
            final d = _runsText(descShelf['description']?['runs']).trim();
            if (d.isNotEmpty) description = d;
          }

          // Albums / Singles & EPs / Fans also like carousels
          final carousel = section?['musicCarouselShelfRenderer'];
          if (carousel is Map) {
            final shelfTitle = _runsText(
              carousel['header']?['musicCarouselShelfBasicHeaderRenderer']
                  ?['title']?['runs'],
            ).toLowerCase();
            final isAlbumsShelf = shelfTitle.contains('album');
            final isSinglesShelf = shelfTitle.contains('single');
            final isRelatedShelf = shelfTitle.contains('fans') ||
                shelfTitle.contains('might also like') ||
                shelfTitle.contains('similar');
            if (!isAlbumsShelf && !isSinglesShelf && !isRelatedShelf) continue;

            final contents = carousel['contents'];
            if (contents is! List) continue;
            if (isRelatedShelf) {
              for (final entry in contents) {
                final r = entry?['musicTwoRowItemRenderer'];
                if (r is! Map) continue;
                final relName = _runsText(r['title']?['runs']).trim();
                if (relName.isEmpty) continue;
                final relBid = r['navigationEndpoint']?['browseEndpoint']
                    ?['browseId'] as String?;
                final relThumb = _bestThumb(
                  r['thumbnailRenderer']?['musicThumbnailRenderer']
                      ?['thumbnail']?['thumbnails'],
                );
                relatedArtists.add(ArtistRelated(
                  name: relName,
                  thumbnail: relThumb ?? '',
                  browseId: relBid,
                ));
              }
              continue;
            }
            for (final entry in contents) {
              final r = entry?['musicTwoRowItemRenderer'];
              if (r is! Map) continue;
              final title = _runsText(r['title']?['runs']).trim();
              if (title.isEmpty) continue;
              final rawSub = _runsText(r['subtitle']?['runs']).trim();
              final yearMatch = _yearRe.firstMatch(rawSub);
              final year = yearMatch != null ? int.tryParse(yearMatch.group(0)!) : null;
              final browseId = r['navigationEndpoint']?['browseEndpoint']
                  ?['browseId'] as String?;
              final thumb = _bestThumb(
                r['thumbnailRenderer']?['musicThumbnailRenderer']?['thumbnail']
                    ?['thumbnails'],
              );
              final isSingle = isSinglesShelf ||
                  rawSub.toLowerCase().contains('single') ||
                  rawSub.toLowerCase().contains('ep');
              final normalizedSub = rawSub.isNotEmpty
                  ? rawSub.replaceAll('•', '·')
                  : (isSingle
                      ? (year != null ? 'Single · $year' : 'Single')
                      : (year != null ? 'Album · $year' : 'Album'));
              releases.add(
                ArtistRelease(
                  title: title,
                  subtitle: normalizedSub,
                  thumbnail: thumb ?? '',
                  browseId: browseId,
                  year: year,
                  isSingle: isSingle,
                ),
              );
            }
          }
        }
      }

      final latestRelease = pickLatestRelease(releases);
      final sortedReleases = List<ArtistRelease>.from(releases)
        ..sort((a, b) => (b.year ?? -1).compareTo(a.year ?? -1));

      return ArtistPageData(
        name: name,
        channelId: resolvedChannelId,
        subscribed: subscribed,
        heroImageUrl: heroUrl,
        subscribers: subscribers,
        monthlyAudience: monthlyAudience,
        description: description,
        latestRelease: latestRelease,
        releases: sortedReleases,
        relatedArtists: relatedArtists,
        topSongs: topSongs,
      );
    } catch (_) {
      return null;
    }
  }

  /// Picks the newest release by highest parsed year; preserves original shelf
  /// order (YT Music orders each shelf newest-first) and favors Singles on ties
  /// since singles typically follow albums.
  static ArtistRelease? pickLatestRelease(List<ArtistRelease> releases) {
    if (releases.isEmpty) return null;
    ArtistRelease best = releases.first;
    for (final r in releases.skip(1)) {
      final bestY = best.year ?? -1;
      final curY = r.year ?? -1;
      if (curY > bestY) {
        best = r;
      } else if (curY == bestY && r.isSingle && !best.isSingle) {
        best = r;
      }
    }
    return best;
  }

  static MediaItem? _parseSongItem(Map item, String fallbackArtist) {
    try {
      final videoId = item['playlistItemData']?['videoId'] as String?;
      if (videoId == null || videoId.isEmpty) return null;
      final flex = item['flexColumns'];
      if (flex is! List || flex.isEmpty) return null;
      final title = _runsText(
        flex[0]?['musicResponsiveListItemFlexColumnRenderer']?['text']?['runs'],
      ).trim();
      if (title.isEmpty) return null;

      String artist = fallbackArtist;
      if (flex.length > 1) {
        final subRuns = flex[1]?['musicResponsiveListItemFlexColumnRenderer']
            ?['text']?['runs'];
        final subText = _runsText(subRuns).trim();
        if (subText.isNotEmpty) {
          artist = subText.split('•').first.trim();
        }
      }

      String? album;
      if (flex.length > 2) {
        final albumText = _runsText(
          flex[2]?['musicResponsiveListItemFlexColumnRenderer']?['text']
              ?['runs'],
        ).trim();
        if (albumText.isNotEmpty) album = albumText;
      }

      final thumb = _bestThumb(
        item['thumbnail']?['musicThumbnailRenderer']?['thumbnail']
            ?['thumbnails'],
      );
      return MediaItem(
        id: videoId,
        title: title,
        artist: artist,
        album: album,
        artUri: thumb == null
            ? null
            : Uri.tryParse(ThumbUtil.get(thumb, ThumbnailSize.art)),
        extras: {if (thumb != null) 'thumbnail': thumb},
      );
    } catch (_) {
      return null;
    }
  }

  static String _runsText(dynamic runs) {
    if (runs is! List) return '';
    return runs
        .whereType<Map>()
        .map((r) => (r['text'] ?? '').toString())
        .join();
  }

  static String? _bestThumb(dynamic thumbs) {
    if (thumbs is! List || thumbs.isEmpty) return null;
    String? bestUrl;
    var bestW = -1;
    for (final t in thumbs) {
      if (t is! Map) continue;
      final url = t['url'] as String?;
      if (url == null || url.isEmpty) continue;
      final w = (t['width'] as num?)?.toInt() ?? 0;
      if (w >= bestW) {
        bestW = w;
        bestUrl = url;
      }
    }
    return bestUrl;
  }
}
