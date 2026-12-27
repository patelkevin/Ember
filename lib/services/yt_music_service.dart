// services/yt_music_service.dart
//
// On-device YouTube Music API client.
//
// Replaces the SaraGama API (which wrapped `ytmusicapi` on a Render server) by
// calling music.youtube.com's internal `youtubei` endpoints DIRECTLY from the
// device. No external server, no `ytmusicapi` dependency, no Render — so
// results are deterministic per-user (the device's own region) instead of
// varying with a shared server's IP.
//
// Unlike youtube_explode's regular-YouTube search (which returns videos, lyric
// re-uploads, covers, and channel names as "artists"), this hits the YouTube
// MUSIC catalog with the "Songs" filter, yielding clean Art Tracks: real song
// titles, real artist names, album, and square `googleusercontent` album art
// (which ThumbUtil can resize) — matching the quality SaraGama used to give.
//
// The response is a deeply-nested tree of `…Renderer` objects; parsing walks it
// defensively (recursive key collection + per-field guards) so a single shape
// change doesn't throw the whole result away.

import 'dart:convert';

import 'package:http/http.dart' as http;

import 'yt_auth_service.dart';

class YtMusicSong {
  final String videoId;
  final String title;
  final List<String> artists;
  final String album;
  final String thumbnail; // square googleusercontent URL (ThumbUtil-resizable)
  final String duration; // "m:ss" / "h:mm:ss"

  const YtMusicSong({
    required this.videoId,
    required this.title,
    required this.artists,
    required this.album,
    required this.thumbnail,
    required this.duration,
  });
}

/// A YouTube Music album search hit — the *header* only (no track list yet).
/// The track list is fetched lazily via [YtMusicService.albumDetail] using
/// [browseId] (an `MPREb_…` id), mirroring how YT Music opens an album page.
class YtMusicAlbum {
  final String browseId; // MPREb_… — browse this to get the tracks
  final String title;
  final String artist;
  final String year;
  final String thumbnail; // square album cover (ThumbUtil-resizable)

  const YtMusicAlbum({
    required this.browseId,
    required this.title,
    required this.artist,
    required this.year,
    required this.thumbnail,
  });
}

/// A YouTube / YouTube Music playlist with its ordered track list.
///
/// Unlike the Spotify / Apple importers — which scrape (title, artist) strings
/// and must then *guess* the matching YouTube song — this carries real
/// `videoId`s, so importing a YT playlist is exact rather than fuzzy.
class YtMusicPlaylist {
  final String playlistId;
  final String title;
  final String thumbnail;
  final List<YtMusicSong> tracks;

  /// True when paging stopped at [YtMusicService._maxPlaylistPages] before the
  /// playlist ended, so [tracks] is a prefix of the real list.
  final bool truncated;

  const YtMusicPlaylist({
    required this.playlistId,
    required this.title,
    required this.thumbnail,
    required this.tracks,
    this.truncated = false,
  });
}

enum YtHomeShelfKind { songs, cards }

enum YtHomeCardKind { album, playlist }

class YtHomeCard {
  final YtHomeCardKind kind;
  final String id;
  final String title;
  final String subtitle;
  final String thumbnail;

  const YtHomeCard({
    required this.kind,
    required this.id,
    required this.title,
    required this.subtitle,
    required this.thumbnail,
  });

  Map<String, dynamic> toJson() => {
        'kind': kind.name,
        'id': id,
        'title': title,
        'subtitle': subtitle,
        'thumbnail': thumbnail,
      };

  factory YtHomeCard.fromJson(Map<String, dynamic> j) => YtHomeCard(
        kind: j['kind'] == 'album'
            ? YtHomeCardKind.album
            : YtHomeCardKind.playlist,
        id: j['id'] as String? ?? '',
        title: j['title'] as String? ?? '',
        subtitle: j['subtitle'] as String? ?? '',
        thumbnail: j['thumbnail'] as String? ?? '',
      );
}

class YtHomeShelf {
  final String title;
  final YtHomeShelfKind kind;
  final List<YtMusicSong> songs;
  final List<YtHomeCard> cards;

  const YtHomeShelf({
    required this.title,
    required this.kind,
    this.songs = const [],
    this.cards = const [],
  });

  bool get isEmpty =>
      kind == YtHomeShelfKind.songs ? songs.isEmpty : cards.isEmpty;

  Map<String, dynamic> toJson() => {
        'title': title,
        'kind': kind.name,
        'songs': songs
            .map((s) => {
                  'videoId': s.videoId,
                  'title': s.title,
                  'artists': s.artists,
                  'album': s.album,
                  'thumbnail': s.thumbnail,
                  'duration': s.duration,
                })
            .toList(),
        'cards': cards.map((c) => c.toJson()).toList(),
      };

  factory YtHomeShelf.fromJson(Map<String, dynamic> j) {
    final kind = j['kind'] == 'songs'
        ? YtHomeShelfKind.songs
        : YtHomeShelfKind.cards;
    final songsRaw = (j['songs'] as List?) ?? const [];
    final cardsRaw = (j['cards'] as List?) ?? const [];
    return YtHomeShelf(
      title: j['title'] as String? ?? '',
      kind: kind,
      songs: songsRaw
          .whereType<Map>()
          .map((m) => YtMusicSong(
                videoId: m['videoId'] as String? ?? '',
                title: m['title'] as String? ?? '',
                artists: ((m['artists'] as List?) ?? const [])
                    .map((e) => YtMusicService.cleanArtistLabel(e.toString()))
                    .where((e) => e.isNotEmpty)
                    .toList(),
                album: m['album'] as String? ?? '',
                thumbnail: m['thumbnail'] as String? ?? '',
                duration: m['duration'] as String? ?? '',
              ))
          .where((s) => s.videoId.isNotEmpty && s.title.isNotEmpty)
          .toList(),
      cards: cardsRaw
          .whereType<Map>()
          .map((m) => YtHomeCard.fromJson(Map<String, dynamic>.from(m)))
          .where((c) => c.id.isNotEmpty && c.title.isNotEmpty)
          .toList(),
    );
  }
}

class YtHomeFeedResult {
  final List<YtHomeShelf> shelves;
  final String? continuation;

  const YtHomeFeedResult({
    required this.shelves,
    this.continuation,
  });
}

class YtMoodCategory {
  final String title;
  final String browseId;
  final String params;
  final int colorValue;

  const YtMoodCategory({
    required this.title,
    required this.browseId,
    required this.params,
    required this.colorValue,
  });

  Map<String, dynamic> toJson() => {
        'title': title,
        'browseId': browseId,
        'params': params,
        'colorValue': colorValue,
      };

  factory YtMoodCategory.fromJson(Map<String, dynamic> j) => YtMoodCategory(
        title: j['title'] as String? ?? '',
        browseId: j['browseId'] as String? ?? '',
        params: j['params'] as String? ?? '',
        colorValue: (j['colorValue'] as num?)?.toInt() ?? 0xFF5C5C66,
      );
}

/// A fully-resolved album: the header metadata plus its ordered track list.
/// Returned by [YtMusicService.albumDetail].
class YtMusicAlbumDetail {
  final String browseId;
  final String title;
  final String artist;
  final String year;
  final String thumbnail;
  final List<YtMusicSong> tracks;

  const YtMusicAlbumDetail({
    required this.browseId,
    required this.title,
    required this.artist,
    required this.year,
    required this.thumbnail,
    required this.tracks,
  });
}

class YtMusicService {
  // The youtubei endpoints accept requests with NO innertube API key, so none
  // is stored here — keeping the source free of any Google-API-key-shaped
  // string that secret scanners flag (the public web-client key isn't a real
  // credential, but scanners pattern-match it regardless). Only the WEB_REMIX
  // client version is sent; if a stale version is ever rejected,
  // [_refreshConfig] scrapes a current one from the page.
  static const _defaultClientVersion = '1.20240101.01.00';

  // "Songs" filter param → returns Art Tracks (clean official audio) only.
  static const _songsParams = 'EgWKAQIIAWoMEA4QChADEAQQCRAF';

  // "Albums" filter param → returns album cards (browseId-addressable pages)
  // instead of songs. Same shape as the songs param with the type byte flipped
  // (II→IY), matching YT Music's own search-chip request.
  static const _albumsParams = 'EgWKAQIYAWoMEA4QChADEAQQCRAF';

  static const _ua =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36';

  // Client version refreshed from the music.youtube.com page ONLY after a
  // request fails (lazily, so the happy path is a single request). Lets a
  // rejected/stale client version self-heal without an app update.
  static String? _dynamicClientVersion;

  static String get _clientVersion =>
      _dynamicClientVersion ?? _defaultClientVersion;

  static final RegExp _durationRe = RegExp(r'^\d+(:\d{2})+$');
  static final RegExp _yearRe = RegExp(r'^\d{4}$');

  /// Searches the YouTube Music catalog for songs. Returns clean Art-Track
  /// results, or an empty list on any error (caller treats that as no results).
  static Future<List<YtMusicSong>> searchSongs(String query) async {
    final q = query.trim();
    if (q.isEmpty) return [];

    final first = await _search(q);
    if (first != null) return first;

    // The request failed (e.g. a stale client version was rejected). Refresh
    // the client version from the YT Music page once and retry. Failure-only.
    if (await _refreshConfig()) {
      final second = await _search(q);
      if (second != null) return second;
    }
    return [];
  }

  /// One song-search attempt. Returns the parsed list on a 200 response (an
  /// empty list is a legitimate "no results"), or `null` on any failure
  /// (non-200 / exception) so the caller can refresh the key and retry.
  static Future<List<YtMusicSong>?> _search(String query) async {
    final data = await _postSearch(query, _songsParams);
    if (data == null) return null;
    try {
      return _parseSongs(data);
    } catch (_) {
      return null;
    }
  }

  /// POSTs one youtubei search request with the given filter [params] and
  /// returns the decoded JSON body, or `null` on any failure (non-200 /
  /// exception). Shared by the song and album search paths — they differ only
  /// in the filter param and how the response is parsed.
  static Future<dynamic> _postSearch(String query, String params) async {
    try {
      final res = await http
          .post(
            Uri.parse('https://music.youtube.com/youtubei/v1/search'
                '?prettyPrint=false'),
            headers: const {
              'Content-Type': 'application/json',
              'Origin': 'https://music.youtube.com',
              'User-Agent': _ua,
            },
            body: jsonEncode({
              'context': {
                'client': {
                  'clientName': 'WEB_REMIX',
                  'clientVersion': _clientVersion,
                  'hl': 'en',
                  'gl': 'US',
                }
              },
              'query': query,
              'params': params,
            }),
          )
          .timeout(const Duration(seconds: 10));

      if (res.statusCode != 200) return null;
      return jsonDecode(res.body);
    } catch (_) {
      return null;
    }
  }

  /// Searches the YouTube Music catalog for albums. Returns album *headers*
  /// (browse them via [albumDetail] to get tracks), or an empty list on any
  /// error. Uses the same lazy key-refresh-on-failure path as [searchSongs].
  static Future<List<YtMusicAlbum>> searchAlbums(String query) async {
    final q = query.trim();
    if (q.isEmpty) return [];

    final first = await _searchAlbums(q);
    if (first != null) return first;

    if (await _refreshConfig()) {
      final second = await _searchAlbums(q);
      if (second != null) return second;
    }
    return [];
  }

  /// One album-search attempt. `null` on failure so the caller can refresh the
  /// client version and retry.
  static Future<List<YtMusicAlbum>?> _searchAlbums(String query) async {
    final data = await _postSearch(query, _albumsParams);
    if (data == null) return null;
    try {
      return _parseAlbums(data);
    } catch (_) {
      return null;
    }
  }

  /// Fetches a single album's full track list + header metadata by browsing its
  /// [browseId] (an `MPREb_…` id from [searchAlbums]). Returns `null` on any
  /// error. Same lazy key-refresh-on-failure path as the other endpoints.
  static Future<YtMusicAlbumDetail?> albumDetail(String browseId) async {
    if (browseId.isEmpty) return null;

    final first = await _browseAlbum(browseId);
    if (first != null) return first;

    if (await _refreshConfig()) {
      final second = await _browseAlbum(browseId);
      if (second != null) return second;
    }
    return null;
  }

  /// One album-browse attempt. Returns the parsed album on a 200, or `null` on
  /// any failure so the caller can refresh the key and retry.
  static Future<YtMusicAlbumDetail?> _browseAlbum(String browseId) async {
    try {
      final res = await http
          .post(
            Uri.parse('https://music.youtube.com/youtubei/v1/browse'
                '?prettyPrint=false'),
            headers: const {
              'Content-Type': 'application/json',
              'Origin': 'https://music.youtube.com',
              'User-Agent': _ua,
            },
            body: jsonEncode({
              'context': {
                'client': {
                  'clientName': 'WEB_REMIX',
                  'clientVersion': _clientVersion,
                  'hl': 'en',
                  'gl': 'US',
                }
              },
              'browseId': browseId,
            }),
          )
          .timeout(const Duration(seconds: 10));

      if (res.statusCode != 200) return null;
      return _parseAlbumDetail(jsonDecode(res.body), browseId);
    } catch (_) {
      return null;
    }
  }

  /// Returns the YouTube Music radio / "up next" queue for [videoId] — the same
  /// recommendation pool SaraGama's /recommendation endpoint produced (it
  /// wrapped this exact `next` call). The seed track itself is filtered out.
  /// Empty list on any failure. Uses the same lazy key-refresh-on-failure path
  /// as [searchSongs].
  static Future<List<YtMusicSong>> radio(String videoId) async {
    if (videoId.isEmpty) return [];

    final first = await _next(videoId);
    if (first != null) return first;

    if (await _refreshConfig()) {
      final second = await _next(videoId);
      if (second != null) return second;
    }
    return [];
  }

  /// One `next` attempt. Returns the parsed queue on a 200 (seed removed), or
  /// `null` on any failure so the caller can refresh the key and retry.
  static Future<List<YtMusicSong>?> _next(String videoId) async {
    try {
      final res = await http
          .post(
            Uri.parse('https://music.youtube.com/youtubei/v1/next'
                '?prettyPrint=false'),
            headers: const {
              'Content-Type': 'application/json',
              'Origin': 'https://music.youtube.com',
              'User-Agent': _ua,
            },
            body: jsonEncode({
              'context': {
                'client': {
                  'clientName': 'WEB_REMIX',
                  'clientVersion': _clientVersion,
                  'hl': 'en',
                  'gl': 'US',
                }
              },
              'enablePersistentPlaylistPanel': true,
              'isAudioOnly': true,
              'tunerSettingValue': 'AUTOMIX_SETTING_NORMAL',
              'videoId': videoId,
              'playlistId': 'RDAMVM$videoId', // video radio mix
              'params': 'wAEB', // radio
            }),
          )
          .timeout(const Duration(seconds: 10));

      if (res.statusCode != 200) return null;
      return _parseRadio(jsonDecode(res.body), videoId);
    } catch (_) {
      return null;
    }
  }

  static List<YtMusicSong> _parseRadio(dynamic data, String seedId) {
    final items = <dynamic>[];
    _collect(data, 'playlistPanelVideoRenderer', items);

    final songs = <YtMusicSong>[];
    final seen = <String>{seedId}; // drop the seed track itself
    for (final it in items) {
      if (it is! Map) continue;
      final song = _parseRadioItem(it);
      if (song != null && seen.add(song.videoId)) songs.add(song);
    }
    return songs;
  }

  static YtMusicSong? _parseRadioItem(Map item) {
    final videoId = item['videoId'];
    if (videoId is! String || videoId.isEmpty) return null;

    final title = _runsText(item['title']);
    if (title.isEmpty) return null;

    final artists = <String>[];
    var album = '';
    final byline = item['longBylineText'];
    if (byline is Map && byline['runs'] is List) {
      for (final r in byline['runs']) {
        if (r is! Map) continue;
        final pageType = _pageType(r);
        if (pageType == 'MUSIC_PAGE_TYPE_ARTIST') {
          artists.add((r['text'] ?? '').toString());
        } else if (pageType == 'MUSIC_PAGE_TYPE_ALBUM') {
          album = (r['text'] ?? '').toString();
        }
      }
    }

    final duration = _runsText(item['lengthText']);

    final thumbLists = <dynamic>[];
    _collect(item['thumbnail'] ?? const {}, 'thumbnails', thumbLists);
    var thumbnail = '';
    for (final list in thumbLists) {
      if (list is List && list.isNotEmpty && list.last is Map) {
        thumbnail = (list.last['url'] ?? '').toString();
        if (thumbnail.isNotEmpty) break;
      }
    }

    return YtMusicSong(
      videoId: videoId,
      title: title,
      artists: artists,
      album: album,
      thumbnail: thumbnail,
      duration: duration,
    );
  }

  /// First run's text from a `{ runs: [...] }` text object.
  static String _runsText(dynamic textObj) {
    if (textObj is Map && textObj['runs'] is List) {
      final runs = textObj['runs'] as List;
      if (runs.isNotEmpty && runs.first is Map) {
        return (runs.first['text'] ?? '').toString();
      }
    }
    return '';
  }

  /// Returns plain (unsynced) lyrics for [videoId] from YouTube Music
  /// (source: Musixmatch), or '' if none. Two calls: `next` to find the song's
  /// Lyrics-tab browseId, then `browse` to fetch the text. Used as a fallback
  /// when lrclib has no (synced) lyrics — common for regional tracks.
  static Future<String> lyrics(String videoId) async {
    if (videoId.isEmpty) return '';
    try {
      // 1. Watch panel → locate the Lyrics tab's browseId.
      final nextRes = await http
          .post(
            Uri.parse('https://music.youtube.com/youtubei/v1/next'
                '?prettyPrint=false'),
            headers: const {
              'Content-Type': 'application/json',
              'Origin': 'https://music.youtube.com',
              'User-Agent': _ua,
            },
            body: jsonEncode({
              'context': {
                'client': {
                  'clientName': 'WEB_REMIX',
                  'clientVersion': _clientVersion,
                  'hl': 'en',
                  'gl': 'US',
                }
              },
              'videoId': videoId,
              'playlistId': 'RDAMVM$videoId',
            }),
          )
          .timeout(const Duration(seconds: 10));
      if (nextRes.statusCode != 200) return '';

      final browseId = _lyricsBrowseId(jsonDecode(nextRes.body));
      if (browseId == null) return '';

      // 2. Browse the lyrics tab → extract the text.
      final brRes = await http
          .post(
            Uri.parse('https://music.youtube.com/youtubei/v1/browse'
                '?prettyPrint=false'),
            headers: const {
              'Content-Type': 'application/json',
              'Origin': 'https://music.youtube.com',
              'User-Agent': _ua,
            },
            body: jsonEncode({
              'context': {
                'client': {
                  'clientName': 'WEB_REMIX',
                  'clientVersion': _clientVersion,
                  'hl': 'en',
                  'gl': 'US',
                }
              },
              'browseId': browseId,
            }),
          )
          .timeout(const Duration(seconds: 10));
      if (brRes.statusCode != 200) return '';

      return _lyricsText(jsonDecode(brRes.body));
    } catch (_) {
      return '';
    }
  }

  static String? _lyricsBrowseId(dynamic data) {
    final tabs = <dynamic>[];
    _collect(data, 'tabRenderer', tabs);
    for (final t in tabs) {
      if (t is! Map) continue;
      final bid = t['endpoint']?['browseEndpoint']?['browseId'];
      if (bid is String && bid.startsWith('MPLY')) return bid;
    }
    return null;
  }

  static String _lyricsText(dynamic data) {
    final shelves = <dynamic>[];
    _collect(data, 'musicDescriptionShelfRenderer', shelves);
    for (final s in shelves) {
      if (s is! Map) continue;
      final runs = s['description']?['runs'];
      if (runs is List && runs.isNotEmpty) {
        final text = runs
            .map((r) => r is Map ? (r['text'] ?? '').toString() : '')
            .join();
        if (text.trim().isNotEmpty) return text.trim();
      }
    }
    return '';
  }

  /// Scrapes the current WEB_REMIX client version from the music.youtube.com
  /// page config and caches it. Returns true if a *different* version was found
  /// (so the caller retries). Called only after a failed request — lets a
  /// rejected/stale client version self-heal without an app update. No API key
  /// is fetched or stored; requests are keyless.
  static Future<bool> _refreshConfig() async {
    try {
      final res = await http.get(
        Uri.parse('https://music.youtube.com/'),
        headers: const {'User-Agent': _ua, 'Cookie': 'CONSENT=YES+1'},
      ).timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) return false;

      final ver = RegExp(r'"INNERTUBE_CLIENT_VERSION":\s*"([^"]+)"')
          .firstMatch(res.body)
          ?.group(1);
      if (ver != null && ver.isNotEmpty && ver != _clientVersion) {
        _dynamicClientVersion = ver;
        return true;
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  // ── Parsing ────────────────────────────────────────────────────────────────

  /// Recursively collects every value stored under [key] anywhere in the tree.
  /// Used instead of fixed paths so a structural shift in one branch doesn't
  /// break the whole parse.
  static void _collect(dynamic node, String key, List<dynamic> acc) {
    if (node is Map) {
      node.forEach((k, v) {
        if (k == key) acc.add(v);
        _collect(v, key, acc);
      });
    } else if (node is List) {
      for (final x in node) {
        _collect(x, key, acc);
      }
    }
  }

  static List<YtMusicSong> _parseSongs(dynamic data) {
    final items = <dynamic>[];
    _collect(data, 'musicResponsiveListItemRenderer', items);

    final songs = <YtMusicSong>[];
    final seen = <String>{};
    for (final it in items) {
      if (it is! Map) continue;
      final song = _parseItem(it);
      if (song != null && seen.add(song.videoId)) songs.add(song);
    }
    return songs;
  }

  static YtMusicSong? _parseItem(Map item) {
    // videoId — first watchEndpoint in the item that carries one.
    final watch = <dynamic>[];
    _collect(item, 'watchEndpoint', watch);
    String? videoId;
    for (final w in watch) {
      if (w is Map && w['videoId'] is String) {
        videoId = w['videoId'] as String;
        break;
      }
    }
    if (videoId == null || videoId.isEmpty) return null;

    final flex = item['flexColumns'];
    if (flex is! List || flex.isEmpty) return null;

    final title = _columnText(flex[0]);
    if (title.isEmpty) return null;

    // Subtitle row: artist(s) • album • duration, distinguished by pageType.
    var artists = <String>[];
    var album = '';
    var duration = '';
    if (flex.length > 1) {
      final runs = _columnRuns(flex[1]);
      artists = _extractArtistsFromRuns(runs);
      for (final r in runs) {
        if (r is! Map) continue;
        final text = (r['text'] ?? '').toString();
        if (text.trim().isEmpty) continue;
        final pageType = _pageType(r);
        if (pageType == 'MUSIC_PAGE_TYPE_ALBUM') {
          album = text;
        } else if (_durationRe.hasMatch(text.trim())) {
          duration = text.trim();
        }
      }
    }

    // Largest (last) thumbnail — square googleusercontent album art.
    final thumbLists = <dynamic>[];
    _collect(item['thumbnail'] ?? const {}, 'thumbnails', thumbLists);
    var thumbnail = '';
    for (final list in thumbLists) {
      if (list is List && list.isNotEmpty && list.last is Map) {
        thumbnail = (list.last['url'] ?? '').toString();
        if (thumbnail.isNotEmpty) break;
      }
    }

    return YtMusicSong(
      videoId: videoId,
      title: title,
      artists: artists,
      album: album,
      thumbnail: thumbnail,
      duration: duration,
    );
  }

  // ── Playlists ──────────────────────────────────────────────────────────────

  /// Safety cap on continuation pages (~100 tracks each) so a pathological
  /// playlist can't page forever.
  static const _maxPlaylistPages = 20;

  /// Fetches a YouTube / YouTube Music playlist by its `list=` id, following
  /// continuations until the playlist ends or [_maxPlaylistPages] is hit.
  /// Returns null on any failure.
  static Future<YtMusicPlaylist?> playlist(String playlistId) async {
    final id = playlistId.trim();
    if (id.isEmpty) return null;

    final first = await _browsePlaylist(id);
    if (first != null) return first;

    if (await _refreshConfig()) {
      final second = await _browsePlaylist(id);
      if (second != null) return second;
    }
    return null;
  }

  static Future<YtMusicPlaylist?> _browsePlaylist(String playlistId) async {
    try {
      // YT Music addresses a playlist page as browseId "VL" + playlistId.
      final browseId =
          playlistId.startsWith('VL') ? playlistId : 'VL$playlistId';

      final firstBody = YtAuthService.instance.isSignedIn.value
          ? (await _postBrowseAuthed({'browseId': browseId}) ??
              await _postBrowse({'browseId': browseId}))
          : await _postBrowse({'browseId': browseId});
      if (firstBody == null) return null;

      var title = '';
      var cover = '';
      final headers = <dynamic>[];
      _collect(firstBody, 'musicResponsiveHeaderRenderer', headers);
      if (headers.isEmpty) {
        _collect(firstBody, 'musicDetailHeaderRenderer', headers);
      }
      if (headers.isNotEmpty && headers.first is Map) {
        final h = headers.first as Map;
        title = _runsText(h['title']);
        cover = _largestThumb(h['thumbnail']);
      }

      final tracks = <YtMusicSong>[];
      final seen = <String>{};
      var token = _collectTracks(firstBody, tracks, seen);

      // Follow continuations for playlists longer than the first page.
      var pages = 1;
      while (token != null && pages < _maxPlaylistPages) {
        final next = YtAuthService.instance.isSignedIn.value
            ? (await _postBrowseAuthed({'continuation': token}) ??
                await _postBrowse({'continuation': token}))
            : await _postBrowse({'continuation': token});
        if (next == null) break;
        final before = tracks.length;
        token = _collectTracks(next, tracks, seen);
        pages++;
        if (tracks.length == before) break; // no progress — stop
      }

      if (title.isEmpty && tracks.isEmpty) return null;

      return YtMusicPlaylist(
        playlistId: playlistId,
        title: title.isEmpty ? 'Imported Playlist' : title,
        thumbnail: cover,
        tracks: tracks,
        truncated: token != null && pages >= _maxPlaylistPages,
      );
    } catch (_) {
      return null;
    }
  }

  /// Appends every track row found in [data] to [tracks] (deduped by [seen]) and
  /// returns the next continuation token, or null when there isn't one.
  static String? _collectTracks(
      dynamic data, List<YtMusicSong> tracks, Set<String> seen) {
    final items = <dynamic>[];
    _collect(data, 'musicResponsiveListItemRenderer', items);
    for (final it in items) {
      if (it is! Map) continue;
      final t = _parseTrackRow(it, '', '');
      if (t != null && seen.add(t.videoId)) tracks.add(t);
    }
    return _continuationToken(data);
  }

  /// Current shape nests the token under continuationItemRenderer; the legacy
  /// shape used nextContinuationData. Both are checked.
  static String? _continuationToken(dynamic data) {
    final cont = <dynamic>[];
    _collect(data, 'continuationItemRenderer', cont);
    for (final c in cont) {
      if (c is! Map) continue;
      final tok = c['continuationEndpoint']?['continuationCommand']?['token'];
      if (tok is String && tok.isNotEmpty) return tok;
    }
    final legacy = <dynamic>[];
    _collect(data, 'nextContinuationData', legacy);
    for (final c in legacy) {
      if (c is! Map) continue;
      final tok = c['continuation'];
      if (tok is String && tok.isNotEmpty) return tok;
    }
    return null;
  }

  /// Fetches the signed-in user's YouTube Music Liked Music playlist
  /// (`browseId: 'VLLM'`), paging through continuation tokens so long lists
  /// load completely. Returns `null` if signed out, expired, or on error.
  static Future<List<YtMusicSong>?> fetchLikedSongs({int maxPages = 50}) async {
    if (!YtAuthService.instance.isSignedIn.value) return null;
    final first = await _postBrowseAuthed({'browseId': 'VLLM'});
    if (first == null) return null;

    final tracks = <YtMusicSong>[];
    final seen = <String>{};
    var next = _collectTracks(first, tracks, seen);

    var pages = 1;
    while (next != null && pages < maxPages) {
      final page = await _postBrowseAuthed({'continuation': next});
      if (page == null) break;
      next = _collectTracks(page, tracks, seen);
      pages++;
    }
    return tracks;
  }

  /// Fetches the signed-in Google account's display name and avatar URL via
  /// YouTube Music's authenticated `account/account_menu` endpoint. Returns
  /// `null` if signed out, expired, or on network error. Never logs cookies.
  static Future<({String name, String photoUrl})?> fetchAccountProfile() async {
    if (!YtAuthService.instance.isSignedIn.value) return null;
    final uri = Uri.parse(
      'https://music.youtube.com/youtubei/v1/account/account_menu?prettyPrint=false',
    );
    final auth = YtAuthService.instance.authHeadersFor(uri);
    if (auth == null) return null;

    try {
      final res = await http
          .post(
            uri,
            headers: {
              'Content-Type': 'application/json',
              'User-Agent': _ua,
              ...auth,
            },
            body: jsonEncode({
              'context': {
                'client': {
                  'clientName': 'WEB_REMIX',
                  'clientVersion': _clientVersion,
                  'hl': 'en',
                  'gl': 'US',
                },
              },
            }),
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) return null;

      final data = jsonDecode(res.body);
      String name = '';
      String photo = '';

      void walk(dynamic n) {
        if (name.isNotEmpty && photo.isNotEmpty) return;
        if (n is List) {
          for (final item in n) {
            walk(item);
          }
          return;
        }
        if (n is! Map) return;
        final hdr = n['activeAccountHeaderRenderer'];
        if (hdr is Map) {
          final acctName = hdr['accountName'];
          if (acctName is Map) {
            final simple = acctName['simpleText'];
            if (simple is String && simple.trim().isNotEmpty) {
              name = simple.trim();
            } else {
              name = _runsText(acctName).trim();
            }
          }
          final acctPhoto = hdr['accountPhoto'];
          if (acctPhoto is Map && acctPhoto['thumbnails'] is List) {
            final list = acctPhoto['thumbnails'] as List;
            if (list.isNotEmpty && list.last is Map) {
              final url = list.last['url'];
              if (url is String && url.isNotEmpty) {
                photo = url;
              }
            }
          }
          return;
        }
        for (final v in n.values) {
          walk(v);
        }
      }

      walk(data);
      if (name.isEmpty && photo.isEmpty) return null;
      return (name: name, photoUrl: photo);
    } catch (_) {
      return null;
    }
  }

  /// Fetches the signed-in user's YouTube Music library/saved playlists
  /// (`FEmusic_liked_playlists`, falling back to `FEmusic_library_landing`).
  /// Skips built-in virtual lists like Liked Music (`LM`) and Episodes (`SE`).
  /// Returns `null` if signed out, expired, or on error.
  static Future<List<YtMusicPlaylist>?> fetchUserPlaylists({
    int maxPages = 10,
  }) async {
    if (!YtAuthService.instance.isSignedIn.value) return null;

    final out = <YtMusicPlaylist>[];
    final seen = <String>{};
    var anySuccess = false;

    for (final browseId in const [
      'FEmusic_liked_playlists',
      'FEmusic_library_landing',
    ]) {
      final first = await _postBrowseAuthed({'browseId': browseId});
      if (first == null) continue;
      anySuccess = true;

      var next = _collectUserPlaylists(first, out, seen);
      var pages = 1;
      while (next != null && pages < maxPages) {
        final page = await _postBrowseAuthed({'continuation': next});
        if (page == null) break;
        next = _collectUserPlaylists(page, out, seen);
        pages++;
      }
      if (out.isNotEmpty) break;
    }

    return anySuccess ? out : null;
  }

  static String? _collectUserPlaylists(
    dynamic node,
    List<YtMusicPlaylist> out,
    Set<String> seen,
  ) {
    String? continuation;

    void tryAdd({
      required String rawBrowse,
      required String title,
      required dynamic thumbsNode,
    }) {
      final browseStr = rawBrowse.trim();
      final playlistId =
          browseStr.startsWith('VL') ? browseStr.substring(2) : browseStr;
      final isVirtual = playlistId == 'LM' ||
          playlistId == 'SE' ||
          playlistId == 'SS' ||
          playlistId == 'RL' ||
          playlistId.startsWith('FEmusic_') ||
          playlistId.startsWith('MP') ||
          playlistId.startsWith('UC');
      final looksLikePlaylist = browseStr.startsWith('VL') ||
          playlistId.startsWith('PL') ||
          playlistId.startsWith('RDCLAK') ||
          playlistId.startsWith('OLAK');
      if (playlistId.isEmpty || isVirtual || !looksLikePlaylist) return;
      if (title.isEmpty || !seen.add(playlistId)) return;

      String thumb = '';
      if (thumbsNode is List && thumbsNode.isNotEmpty) {
        final last = thumbsNode.last;
        if (last is Map && last['url'] is String) {
          thumb = last['url'] as String;
        }
      }
      out.add(YtMusicPlaylist(
        playlistId: playlistId,
        title: title,
        thumbnail: thumb,
        tracks: const [],
      ));
    }

    void walk(dynamic n) {
      if (n is List) {
        for (final item in n) {
          walk(item);
        }
        return;
      }
      if (n is! Map) return;

      final cont = n['nextContinuationData']?['continuation'] ??
          n['continuationCommand']?['token'];
      if (cont is String && cont.isNotEmpty && continuation == null) {
        continuation = cont;
      }

      // Grid card layout.
      final card = n['musicTwoRowItemRenderer'];
      if (card is Map) {
        final titleMap = card['title'];
        final titleRuns = titleMap is Map ? titleMap['runs'] : null;
        dynamic titleRunBrowse;
        if (titleRuns is List && titleRuns.isNotEmpty) {
          final first = titleRuns.first;
          if (first is Map) {
            final nav = first['navigationEndpoint'];
            final be = nav is Map ? nav['browseEndpoint'] : null;
            titleRunBrowse = be is Map ? be['browseId'] : null;
          }
        }
        final cardNav = card['navigationEndpoint'];
        final cardBe = cardNav is Map ? cardNav['browseEndpoint'] : null;
        final cardBrowse = cardBe is Map ? cardBe['browseId'] : null;
        final rawBrowse = (cardBrowse ?? titleRunBrowse ?? '').toString();
        final title = _runsText(titleMap).trim();
        final tr = card['thumbnailRenderer'];
        final mtr = tr is Map ? tr['musicThumbnailRenderer'] : null;
        final th = mtr is Map ? mtr['thumbnail'] : null;
        final thumbs = th is Map ? th['thumbnails'] : null;
        tryAdd(rawBrowse: rawBrowse, title: title, thumbsNode: thumbs);
        return;
      }

      // List row layout (common in mobile/older YT Music accounts).
      final row = n['musicResponsiveListItemRenderer'];
      if (row is Map) {
        final flexCols = row['flexColumns'];
        dynamic titleObj;
        dynamic firstRuns;
        if (flexCols is List && flexCols.isNotEmpty) {
          final col = flexCols.first;
          if (col is Map) {
            final fcr = col['musicResponsiveListItemFlexColumnRenderer'];
            titleObj = fcr is Map ? fcr['text'] : null;
            firstRuns = titleObj is Map ? titleObj['runs'] : null;
          }
        }
        dynamic firstRunBrowse;
        if (firstRuns is List && firstRuns.isNotEmpty) {
          final first = firstRuns.first;
          if (first is Map) {
            final nav = first['navigationEndpoint'];
            final be = nav is Map ? nav['browseEndpoint'] : null;
            firstRunBrowse = be is Map ? be['browseId'] : null;
          }
        }
        final rowNav = row['navigationEndpoint'];
        final rowBe = rowNav is Map ? rowNav['browseEndpoint'] : null;
        final rowBrowse = rowBe is Map ? rowBe['browseId'] : null;
        final rawBrowse = (rowBrowse ?? firstRunBrowse ?? '').toString();
        final title = _runsText(titleObj).trim();
        final thWrap = row['thumbnail'];
        final mtr = thWrap is Map ? thWrap['musicThumbnailRenderer'] : null;
        final th = mtr is Map ? mtr['thumbnail'] : null;
        final thumbs = th is Map ? th['thumbnails'] : null;
        tryAdd(rawBrowse: rawBrowse, title: title, thumbsNode: thumbs);
        return;
      }

      for (final v in n.values) {
        walk(v);
      }
    }

    walk(node);
    return continuation;
  }

  /// Fetches the YouTube Music home feed (`browseId: 'FEmusic_home'`), or the
  /// next page when [continuation] is provided. Authenticated when signed in.
  static Future<YtHomeFeedResult?> fetchHomeFeed({String? continuation}) async {
    final extra = (continuation != null && continuation.isNotEmpty)
        ? <String, dynamic>{'continuation': continuation}
        : <String, dynamic>{'browseId': 'FEmusic_home'};
    final body = YtAuthService.instance.isSignedIn.value
        ? await _postBrowseAuthed(extra)
        : await _postBrowse(extra);
    if (body == null) return null;
    return parseHomeFeedResponse(body);
  }

  /// Fetches live Moods & Genres categories from YouTube Music
  /// (`browseId: 'FEmusic_moods_and_genres'`).
  static Future<List<YtMoodCategory>> fetchMoodsAndGenres() async {
    final body = YtAuthService.instance.isSignedIn.value
        ? await _postBrowseAuthed({'browseId': 'FEmusic_moods_and_genres'})
        : await _postBrowse({'browseId': 'FEmusic_moods_and_genres'});
    if (body == null) return const [];
    return parseMoodsAndGenres(body);
  }

  static List<YtMoodCategory> parseMoodsAndGenres(dynamic data) {
    if (data is! Map) return const [];
    final tabs = data['contents']?['singleColumnBrowseResultsRenderer']?['tabs'];
    if (tabs is! List || tabs.isEmpty || tabs.first is! Map) return const [];
    final slr =
        tabs.first['tabRenderer']?['content']?['sectionListRenderer'];
    if (slr is! Map) return const [];
    final sections = slr['contents'];
    if (sections is! List) return const [];

    final result = <YtMoodCategory>[];
    final seen = <String>{};
    // Prefer the first gridRenderer (Moods & moments), then any remaining grids.
    for (final sec in sections) {
      if (sec is! Map) continue;
      final grid = sec['gridRenderer'];
      if (grid is! Map) continue;
      final items = grid['items'];
      if (items is! List) continue;
      for (final raw in items) {
        if (raw is! Map) continue;
        final btn = raw['musicNavigationButtonRenderer'];
        if (btn is! Map) continue;
        final title = _runsText(btn['buttonText']).trim();
        if (title.isEmpty || !seen.add(title)) continue;
        final endpoint = btn['clickCommand']?['browseEndpoint'];
        if (endpoint is! Map) continue;
        final browseId = (endpoint['browseId'] ?? '').toString().trim();
        final params = (endpoint['params'] ?? '').toString().trim();
        if (browseId.isEmpty) continue;
        final colorVal =
            (btn['solid']?['leftStripeColor'] as num?)?.toInt() ?? 0xFF5C5C66;
        result.add(YtMoodCategory(
          title: title,
          browseId: browseId,
          params: params,
          colorValue: colorVal,
        ));
      }
      if (result.isNotEmpty) break;
    }
    return result;
  }

  /// Fetches the lead playlist/track thumbnail for a YouTube Music mood
  /// category (`FEmusic_moods_and_genres_category`).
  static Future<String?> fetchMoodThumbnail(
      String browseId, String params) async {
    final extra = <String, dynamic>{
      'browseId': browseId,
      if (params.isNotEmpty) 'params': params,
    };
    final body = YtAuthService.instance.isSignedIn.value
        ? await _postBrowseAuthed(extra)
        : await _postBrowse(extra);
    if (body == null) return null;

    final twoRows = <dynamic>[];
    _collect(body, 'musicTwoRowItemRenderer', twoRows);
    for (final item in twoRows) {
      if (item is! Map) continue;
      final thumb = _largestThumb(item['thumbnailRenderer']);
      if (thumb.isNotEmpty) return thumb;
    }

    final listRows = <dynamic>[];
    _collect(body, 'musicResponsiveListItemRenderer', listRows);
    for (final item in listRows) {
      if (item is! Map) continue;
      final thumb = _largestThumb(item['thumbnail']);
      if (thumb.isNotEmpty) return thumb;
    }
    return null;
  }

  /// Fetches real trending / top songs from YouTube Music Charts
  /// (`browseId: 'FEmusic_charts'`). Uses the Global chart selector and falls
  /// back to the official Top Songs chart playlist if the shelf structure
  /// differs for the account region.
  static Future<List<YtMusicSong>> fetchTrendingSongs({int limit = 10}) async {
    final extra = <String, dynamic>{
      'browseId': 'FEmusic_charts',
      'formData': {
        'selectedValues': ['ZZ'],
      },
    };
    final body = YtAuthService.instance.isSignedIn.value
        ? await _postBrowseAuthed(extra)
        : await _postBrowse(extra);
    final parsed = body != null ? parseChartsResponse(body, limit: limit) : const <YtMusicSong>[];
    if (parsed.isNotEmpty) return parsed;

    // Secondary attempt: default region charts without formData.
    final regionalBody = YtAuthService.instance.isSignedIn.value
        ? await _postBrowseAuthed({'browseId': 'FEmusic_charts'})
        : await _postBrowse({'browseId': 'FEmusic_charts'});
    final regional = regionalBody != null
        ? parseChartsResponse(regionalBody, limit: limit)
        : const <YtMusicSong>[];
    if (regional.isNotEmpty) return regional;

    // Fallback: collect the first playlist linked inside FEmusic_charts
    // (typically Daily Top Music Videos / Top 100 Songs).
    final src = body ?? regionalBody;
    if (src != null) {
      final twoRows = <dynamic>[];
      _collect(src, 'musicTwoRowItemRenderer', twoRows);
      for (final row in twoRows) {
        if (row is! Map) continue;
        final bid = row['navigationEndpoint']?['browseEndpoint']?['browseId']
            as String?;
        if (bid != null && (bid.startsWith('VL') || bid.startsWith('PL'))) {
          final pl = await playlist(bid);
          if (pl != null && pl.tracks.isNotEmpty) {
            return pl.tracks.take(limit).toList();
          }
        }
      }
    }

    // Last resort: search current global chart songs.
    final results = await searchSongs('Top 100 Songs Global');
    return results.take(limit).toList();
  }

  /// Pure parser for an InnerTube `FEmusic_charts` response. Prioritizes
  /// "Trending" / "Top songs" shelves and deduplicates by `videoId`.
  static List<YtMusicSong> parseChartsResponse(
    dynamic body, {
    int limit = 10,
  }) {
    if (body is! Map) return const [];
    final tabs =
        body['contents']?['singleColumnBrowseResultsRenderer']?['tabs'];
    if (tabs is! List || tabs.isEmpty || tabs.first is! Map) return const [];
    final slr =
        tabs.first['tabRenderer']?['content']?['sectionListRenderer'];
    if (slr is! Map) return const [];
    final sections = slr['contents'];
    if (sections is! List) return const [];

    final preferred = <YtMusicSong>[];
    final fallback = <YtMusicSong>[];
    final seen = <String>{};

    void collectSongsFromSection(Map section, List<YtMusicSong> target) {
      final rows = <dynamic>[];
      _collect(section, 'musicResponsiveListItemRenderer', rows);
      for (final row in rows) {
        if (row is! Map) continue;
        final song = _parseChartSongRow(row);
        if (song != null && seen.add(song.videoId)) {
          target.add(song);
        }
      }
      if (target.isEmpty) {
        final twoRows = <dynamic>[];
        _collect(section, 'musicTwoRowItemRenderer', twoRows);
        for (final row in twoRows) {
          if (row is! Map) continue;
          final vid = row['navigationEndpoint']?['watchEndpoint']?['videoId']
              as String?;
          if (vid == null || vid.isEmpty || !seen.add(vid)) continue;
          final title = _runsText(row['title']).trim();
          if (title.isEmpty) continue;
          final subRuns = row['subtitle']?['runs'];
          final artists = subRuns is List
              ? _extractArtistsFromRuns(subRuns)
                  .map(cleanArtistLabel)
                  .where((a) => a.isNotEmpty)
                  .toList()
              : const <String>[];
          final thumb = _largestThumb(row['thumbnailRenderer']);
          target.add(YtMusicSong(
            videoId: vid,
            title: title,
            artists: artists,
            album: '',
            thumbnail: thumb,
            duration: '',
          ));
        }
      }
    }

    for (final sec in sections) {
      if (sec is! Map) continue;
      final shelf = sec['musicCarouselShelfRenderer'] ??
          sec['musicShelfRenderer'];
      if (shelf is! Map) continue;
      final header = _runsText(
        shelf['header']?['musicCarouselShelfBasicHeaderRenderer']?['title'] ??
            shelf['title'],
      ).toLowerCase();
      final isTrending = header.contains('trending') ||
          header.contains('top songs') ||
          header.contains('top music videos') ||
          header.contains('daily top');
      collectSongsFromSection(shelf, isTrending ? preferred : fallback);
    }

    final combined = preferred.isNotEmpty ? preferred : fallback;
    return combined.take(limit).toList();
  }

  static YtMusicSong? _parseChartSongRow(Map r) {
    final videoId = (r['playlistItemData']?['videoId'] as String?) ??
        (r['overlay']?['musicItemThumbnailOverlayRenderer']?['content']
                ?['musicPlayButtonRenderer']?['playNavigationEndpoint']
            ?['watchEndpoint']?['videoId'] as String?) ??
        (r['navigationEndpoint']?['watchEndpoint']?['videoId'] as String?) ??
        '';
    if (videoId.isEmpty) return null;

    final flexCols = r['flexColumns'];
    if (flexCols is! List || flexCols.isEmpty) return null;
    final title = _runsText(
      flexCols[0]?['musicResponsiveListItemFlexColumnRenderer']?['text'],
    ).trim();
    if (title.isEmpty) return null;

    var artists = <String>[];
    var duration = '';
    if (flexCols.length > 1) {
      final subRuns =
          flexCols[1]?['musicResponsiveListItemFlexColumnRenderer']?['text']
              ?['runs'];
      if (subRuns is List) {
        artists = _extractArtistsFromRuns(subRuns)
            .map(cleanArtistLabel)
            .where((a) => a.isNotEmpty)
            .toList();
        for (final run in subRuns) {
          if (run is! Map) continue;
          final t = (run['text'] ?? '').toString().trim();
          if (RegExp(r'^\d+:\d{2}(:\d{2})?$').hasMatch(t)) duration = t;
        }
      }
    }

    final thumb = _largestThumb(r['thumbnail']);
    return YtMusicSong(
      videoId: videoId,
      title: title,
      artists: artists,
      album: '',
      thumbnail: thumb,
      duration: duration,
    );
  }

  /// Fetches songs and an optional lead banner for a mood/genre category.
  /// Tries the real `FEmusic_moods_and_genres_category` page first and falls
  /// back cleanly to a mood song search if the page contains no direct tracks.
  static Future<({String? banner, List<YtMusicSong> songs})> fetchMoodSongs(
    YtMoodCategory category, {
    int limit = 25,
  }) async {
    String? banner;
    final songs = <YtMusicSong>[];
    final seen = <String>{};

    if (category.browseId.isNotEmpty) {
      final extra = <String, dynamic>{
        'browseId': category.browseId,
        if (category.params.isNotEmpty) 'params': category.params,
      };
      final body = YtAuthService.instance.isSignedIn.value
          ? await _postBrowseAuthed(extra)
          : await _postBrowse(extra);
      if (body != null) {
        final listRows = <dynamic>[];
        _collect(body, 'musicResponsiveListItemRenderer', listRows);
        for (final row in listRows) {
          if (row is! Map) continue;
          final s = _parseChartSongRow(row);
          if (s != null && seen.add(s.videoId)) {
            banner ??= s.thumbnail.isNotEmpty ? s.thumbnail : null;
            songs.add(s);
          }
        }

        // If no direct songs were listed, grab the first featured playlist banner.
        if (songs.isEmpty) {
          final twoRows = <dynamic>[];
          _collect(body, 'musicTwoRowItemRenderer', twoRows);
          String? playlistBrowseId;
          for (final item in twoRows) {
            if (item is! Map) continue;
            final thumb = _largestThumb(item['thumbnailRenderer']);
            if (thumb.isNotEmpty) banner ??= thumb;
            final bid = item['navigationEndpoint']?['browseEndpoint']
                ?['browseId'] as String?;
            if (playlistBrowseId == null &&
                bid != null &&
                (bid.startsWith('VL') || bid.startsWith('PL'))) {
              playlistBrowseId = bid;
            }
          }
          if (playlistBrowseId != null) {
            final detail = await playlist(playlistBrowseId);
            if (detail != null && detail.tracks.isNotEmpty) {
              banner ??= detail.thumbnail.isNotEmpty ? detail.thumbnail : null;
              for (final t in detail.tracks) {
                if (t.videoId.isNotEmpty && seen.add(t.videoId)) {
                  songs.add(t);
                }
              }
            }
          }
        }
      }
    }

    if (songs.isEmpty) {
      final searched = await searchSongs('${category.title} music');
      for (final s in searched) {
        if (s.videoId.isNotEmpty && seen.add(s.videoId)) {
          banner ??= s.thumbnail.isNotEmpty ? s.thumbnail : null;
          songs.add(s);
        }
      }
    }

    return (banner: banner, songs: songs.take(limit).toList());
  }

  /// Parses an InnerTube `FEmusic_home` (or `sectionListContinuation`)
  /// response into ordered shelves and an optional continuation token.
  static YtHomeFeedResult parseHomeFeedResponse(dynamic data) {
    if (data is! Map) return const YtHomeFeedResult(shelves: []);

    Map? sectionList;
    final contList = data['continuationContents']?['sectionListContinuation'];
    if (contList is Map) {
      sectionList = contList;
    } else {
      final tabs = data['contents']?['singleColumnBrowseResultsRenderer']?['tabs'];
      if (tabs is List && tabs.isNotEmpty && tabs.first is Map) {
        final slr = tabs.first['tabRenderer']?['content']?['sectionListRenderer'];
        if (slr is Map) sectionList = slr;
      }
      sectionList ??= data['contents']?['sectionListRenderer'] as Map?;
    }

    List<dynamic>? rawContents = sectionList?['contents'] as List?;
    if (rawContents == null) {
      final actions = data['onResponseReceivedActions'];
      if (actions is List && actions.isNotEmpty && actions.first is Map) {
        final items = actions.first['appendContinuationItemsAction']
            ?['continuationItems'];
        if (items is List) rawContents = items;
      }
    }

    final shelves = <YtHomeShelf>[];
    if (rawContents != null) {
      for (final entry in rawContents) {
        if (entry is! Map) continue;
        final shelf = _parseHomeShelfEntry(entry);
        if (shelf != null && !shelf.isEmpty) {
          shelves.add(shelf);
        }
      }
    }

    final token = _extractHomeContinuation(sectionList ?? data, rawContents);
    return YtHomeFeedResult(shelves: shelves, continuation: token);
  }

  static String? _extractHomeContinuation(
    dynamic node, [
    List<dynamic>? extraContents,
  ]) {
    String? scanItems(List<dynamic>? items) {
      if (items == null) return null;
      for (final item in items) {
        if (item is Map && item['continuationItemRenderer'] is Map) {
          final tok = item['continuationItemRenderer']?['continuationEndpoint']
              ?['continuationCommand']?['token'] as String?;
          if (tok != null && tok.isNotEmpty) return tok;
        }
      }
      return null;
    }

    if (node is Map) {
      final continuations = node['continuations'];
      if (continuations is List) {
        for (final c in continuations) {
          if (c is Map) {
            final tok = (c['nextContinuationData']?['continuation'] ??
                c['reloadContinuationData']?['continuation'] ??
                c['continuationCommand']?['token']) as String?;
            if (tok != null && tok.isNotEmpty) return tok;
          }
        }
      }
      final fromContents = scanItems(node['contents'] as List?);
      if (fromContents != null) return fromContents;
    }
    final fromExtra = scanItems(extraContents);
    if (fromExtra != null) return fromExtra;
    return _continuationToken(node);
  }

  static YtHomeShelf? _parseHomeShelfEntry(Map entry) {
    String title = '';
    List<dynamic>? items;

    final carousel = entry['musicCarouselShelfRenderer'] ??
        entry['musicImmersiveCarouselShelfRenderer'];
    if (carousel is Map) {
      title = _runsText(
          carousel['header']?['musicCarouselShelfBasicHeaderRenderer']?['title']);
      items = carousel['contents'] as List?;
    } else if (entry['musicShelfRenderer'] is Map) {
      final msr = entry['musicShelfRenderer'] as Map;
      title = _runsText(msr['title']);
      items = msr['contents'] as List?;
    } else {
      return null;
    }

    if (title.trim().isEmpty || items == null || items.isEmpty) return null;

    final songCandidates = <_HomeSongCandidate>[];
    final cards = <YtHomeCard>[];
    final seenCardIds = <String>{};

    for (final raw in items) {
      if (raw is! Map) continue;
      if (raw['musicResponsiveListItemRenderer'] is Map) {
        final item = raw['musicResponsiveListItemRenderer'] as Map;
        final candidate = _parseHomeResponsiveSong(item);
        if (candidate != null) songCandidates.add(candidate);
      } else if (raw['musicTwoRowItemRenderer'] is Map) {
        final item = raw['musicTwoRowItemRenderer'] as Map;
        final parsed = _parseHomeTwoRowItem(item);
        if (parsed.song != null) {
          songCandidates.add(parsed.song!);
        } else if (parsed.card != null && seenCardIds.add(parsed.card!.id)) {
          cards.add(parsed.card!);
        }
      }
    }

    final songs = _resolvePreferredAudioSongs(songCandidates);

    if (songs.isNotEmpty && (cards.isEmpty || songs.length >= cards.length)) {
      return YtHomeShelf(
        title: title.trim(),
        kind: YtHomeShelfKind.songs,
        songs: songs,
      );
    }
    if (cards.isNotEmpty) {
      return YtHomeShelf(
        title: title.trim(),
        kind: YtHomeShelfKind.cards,
        cards: cards,
      );
    }
    return null;
  }

  static List<YtMusicSong> _resolvePreferredAudioSongs(
      List<_HomeSongCandidate> candidates) {
    if (candidates.isEmpty) return const [];

    // Group by normalized (title, artist) so if both an audio track (ATV) and
    // a music video (OMV/UGC) exist for the same song, the audio version wins.
    // Video-only items without an audio counterpart are skipped.
    final audioByKey = <String, YtMusicSong>{};
    final orderedKeys = <String>[];

    for (final c in candidates) {
      if (c.isVideoOnly) continue;
      final key = _songDedupeKey(c.song);
      final existing = audioByKey[key];
      if (existing == null || c.isExplicitAudio) {
        if (existing == null) orderedKeys.add(key);
        audioByKey[key] = c.song;
      }
    }

    final seenIds = <String>{};
    final result = <YtMusicSong>[];
    for (final k in orderedKeys) {
      final s = audioByKey[k]!;
      if (seenIds.add(s.videoId)) result.add(s);
    }
    return result;
  }

  static String _songDedupeKey(YtMusicSong s) {
    final t = s.title.toLowerCase().trim();
    final a = s.artists.join(', ').toLowerCase().trim();
    return '$t|$a';
  }

  static _HomeSongCandidate? _parseHomeResponsiveSong(Map item) {
    final videoType = _responsiveItemVideoType(item);
    if (_isVideoOnlyType(videoType)) {
      return null;
    }
    final song = _parseTrackRow(item, '', '');
    if (song == null || song.videoId.isEmpty || song.title.isEmpty) return null;
    return _HomeSongCandidate(
      song: song,
      isExplicitAudio: _isExplicitAudioType(videoType),
      isVideoOnly: false,
    );
  }

  static _TwoRowParseResult _parseHomeTwoRowItem(Map item) {
    final aspect = item['aspectRatio'] as String? ?? '';
    if (aspect == 'MUSIC_TWO_ROW_ITEM_THUMBNAIL_ASPECT_RATIO_RECTANGLE_16_9') {
      return const _TwoRowParseResult();
    }

    final title = _runsText(item['title']).trim();
    if (title.isEmpty) return const _TwoRowParseResult();

    final subtitle = _cleanRunsSubtitle(item['subtitle']);
    final thumb = _largestThumb(item['thumbnailRenderer']);
    final nav = item['navigationEndpoint'];
    if (nav is! Map) return const _TwoRowParseResult();

    final browse = nav['browseEndpoint'];
    if (browse is Map) {
      final browseId = (browse['browseId'] ?? '').toString().trim();
      if (browseId.isEmpty) return const _TwoRowParseResult();

      final pageType = browse['browseEndpointContextSupportedConfigs']
          ?['browseEndpointContextMusicConfig']?['pageType'] as String?;

      if (pageType == 'MUSIC_PAGE_TYPE_ALBUM' ||
          browseId.startsWith('MPREb_')) {
        return _TwoRowParseResult(
          card: YtHomeCard(
            kind: YtHomeCardKind.album,
            id: browseId,
            title: title,
            subtitle: subtitle,
            thumbnail: thumb,
          ),
        );
      }

      if (pageType == 'MUSIC_PAGE_TYPE_PLAYLIST' ||
          browseId.startsWith('VL') ||
          browseId.startsWith('RDCLAK') ||
          browseId.startsWith('RDAMPL') ||
          browseId.startsWith('PL')) {
        return _TwoRowParseResult(
          card: YtHomeCard(
            kind: YtHomeCardKind.playlist,
            id: browseId,
            title: title,
            subtitle: subtitle,
            thumbnail: thumb,
          ),
        );
      }

      // Artist, podcast show, channel, etc. — skip unknown items cleanly.
      return const _TwoRowParseResult();
    }

    final watch = nav['watchEndpoint'];
    if (watch is Map) {
      final videoId = (watch['videoId'] ?? '').toString().trim();
      if (videoId.isEmpty) return const _TwoRowParseResult();
      final videoType = watch['watchEndpointMusicSupportedConfigs']
          ?['watchEndpointMusicConfig']?['musicVideoType'] as String?;
      if (_isVideoOnlyType(videoType)) {
        return const _TwoRowParseResult();
      }
      final isExplicitAudio = _isExplicitAudioType(videoType);
      if (!isExplicitAudio && _looksLikeVideoSubtitle(subtitle)) {
        return const _TwoRowParseResult();
      }
      final artistPart = subtitle
          .split('•')
          .map((e) => e.trim())
          .firstWhere(
            (e) => !isNonArtistLabel(e),
            orElse: () => '',
          );
      final artists = artistPart
          .split(RegExp(r'\s*[,&]\s*'))
          .map((e) => e.trim())
          .where((e) => !isNonArtistLabel(e))
          .toList();
      return _TwoRowParseResult(
        song: _HomeSongCandidate(
          song: YtMusicSong(
            videoId: videoId,
            title: title,
            artists: artists,
            album: '',
            thumbnail: thumb,
            duration: '',
          ),
          isExplicitAudio: isExplicitAudio,
          isVideoOnly: false,
        ),
      );
    }

    return const _TwoRowParseResult();
  }

  static String? _responsiveItemVideoType(Map item) {
    final flexCols = item['flexColumns'];
    if (flexCols is List && flexCols.isNotEmpty) {
      final runs = _columnRuns(flexCols.first);
      if (runs.isNotEmpty && runs.first is Map) {
        final vt = runs.first['navigationEndpoint']?['watchEndpoint']
                ?['watchEndpointMusicSupportedConfigs']
            ?['watchEndpointMusicConfig']?['musicVideoType'] as String?;
        if (vt != null && vt.isNotEmpty) return vt;
      }
    }
    final ov = item['overlay']?['musicItemThumbnailOverlayRenderer']
            ?['content']?['musicPlayButtonRenderer']?['playNavigationEndpoint']
        ?['watchEndpoint']?['watchEndpointMusicSupportedConfigs']
        ?['watchEndpointMusicConfig']?['musicVideoType'] as String?;
    return ov;
  }

  static bool _isVideoOnlyType(String? videoType) =>
      videoType == 'MUSIC_VIDEO_TYPE_OMV' ||
      videoType == 'MUSIC_VIDEO_TYPE_UGC' ||
      videoType == 'MUSIC_VIDEO_TYPE_PODCAST_EPISODE';

  static bool _isExplicitAudioType(String? videoType) =>
      videoType == 'MUSIC_VIDEO_TYPE_ATV' ||
      videoType == 'MUSIC_VIDEO_TYPE_PRIVATELY_OWNED_TRACK';

  static bool _looksLikeVideoSubtitle(String subtitle) {
    final lower = subtitle.toLowerCase();
    return lower.contains(' views') || lower.contains(' view');
  }

  static String _cleanRunsSubtitle(dynamic subtitleNode) {
    if (subtitleNode is! Map) return '';
    final runs = subtitleNode['runs'];
    if (runs is! List) return '';
    return runs
        .whereType<Map>()
        .map((r) => (r['text'] ?? '').toString())
        .join()
        .trim();
  }

  /// Public wrapper around authenticated / anonymous InnerTube `browse`
  /// calls so feature services (e.g. [ExploreService]) reuse the same session
  /// and timeout handling without duplicating HTTP logic.
  static Future<dynamic> postBrowsePublic(
    Map<String, dynamic> extra, {
    String? glOverride,
  }) async {
    final payload = Map<String, dynamic>.from(extra);
    if (glOverride != null && glOverride.isNotEmpty) {
      return _postBrowseWithRegion(payload, glOverride);
    }
    return YtAuthService.instance.isSignedIn.value
        ? _postBrowseAuthed(payload)
        : _postBrowse(payload);
  }

  static Future<dynamic> _postBrowseWithRegion(
    Map<String, dynamic> extra,
    String gl,
  ) async {
    final uri = Uri.parse(
        'https://music.youtube.com/youtubei/v1/browse?prettyPrint=false');
    final auth = YtAuthService.instance.isSignedIn.value
        ? YtAuthService.instance.authHeadersFor(uri)
        : null;
    try {
      final res = await http
          .post(
            uri,
            headers: {
              'Content-Type': 'application/json',
              'User-Agent': _ua,
              if (auth != null) ...auth,
            },
            body: jsonEncode({
              'context': {
                'client': {
                  'clientName': 'WEB_REMIX',
                  'clientVersion': _clientVersion,
                  'hl': 'en',
                  'gl': gl,
                }
              },
              ...extra,
            }),
          )
          .timeout(const Duration(seconds: 15));
      if (res.statusCode == 200) return jsonDecode(res.body);
      return null;
    } catch (_) {
      return null;
    }
  }

  /// POSTs one authenticated youtubei `browse` request. Only clears the
  /// session when the response clearly indicates the session is invalid.
  static Future<dynamic> _postBrowseAuthed(Map<String, dynamic> extra) async {
    final uri = Uri.parse(
        'https://music.youtube.com/youtubei/v1/browse?prettyPrint=false');
    final auth = YtAuthService.instance.authHeadersFor(uri);
    if (auth == null) return null;

    try {
      final res = await http
          .post(
            uri,
            headers: {
              'Content-Type': 'application/json',
              'User-Agent': _ua,
              ...auth,
            },
            body: jsonEncode({
              'context': {
                'client': {
                  'clientName': 'WEB_REMIX',
                  'clientVersion': _clientVersion,
                  'hl': 'en',
                  'gl': 'US',
                }
              },
              ...extra,
            }),
          )
          .timeout(const Duration(seconds: 15));

      if (res.statusCode == 200) return jsonDecode(res.body);
      if (YtAuthService.instance.isSessionInvalidResponse(
          res.statusCode, res.body)) {
        await YtAuthService.instance.signOut();
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  /// POSTs one youtubei `browse` request with [extra] merged into the body.
  /// Returns the decoded JSON, or null on any failure.
  static Future<dynamic> _postBrowse(Map<String, dynamic> extra) async {
    try {
      final res = await http
          .post(
            Uri.parse('https://music.youtube.com/youtubei/v1/browse'
                '?prettyPrint=false'),
            headers: const {
              'Content-Type': 'application/json',
              'Origin': 'https://music.youtube.com',
              'User-Agent': _ua,
            },
            body: jsonEncode({
              'context': {
                'client': {
                  'clientName': 'WEB_REMIX',
                  'clientVersion': _clientVersion,
                  'hl': 'en',
                  'gl': 'US',
                }
              },
              ...extra,
            }),
          )
          .timeout(const Duration(seconds: 15));

      if (res.statusCode != 200) return null;
      return jsonDecode(res.body);
    } catch (_) {
      return null;
    }
  }

  // ── Album parsing ──────────────────────────────────────────────────────────

  static List<YtMusicAlbum> _parseAlbums(dynamic data) {
    final items = <dynamic>[];
    _collect(data, 'musicResponsiveListItemRenderer', items);

    final albums = <YtMusicAlbum>[];
    final seen = <String>{};
    for (final it in items) {
      if (it is! Map) continue;
      final album = _parseAlbumItem(it);
      if (album != null && seen.add(album.browseId)) albums.add(album);
    }
    return albums;
  }

  static YtMusicAlbum? _parseAlbumItem(Map item) {
    // browseId — the album's own browse endpoint (MPREb_… / pageType ALBUM).
    final navs = <dynamic>[];
    _collect(item, 'browseEndpoint', navs);
    String? browseId;
    for (final n in navs) {
      if (n is! Map) continue;
      final bid = n['browseId'];
      if (bid is! String || bid.isEmpty) continue;
      final pageType = n['browseEndpointContextSupportedConfigs']
              ?['browseEndpointContextMusicConfig']?['pageType'];
      if (pageType == 'MUSIC_PAGE_TYPE_ALBUM' || bid.startsWith('MPREb')) {
        browseId = bid;
        break;
      }
    }
    if (browseId == null) return null;

    final flex = item['flexColumns'];
    if (flex is! List || flex.isEmpty) return null;

    final title = _columnText(flex[0]);
    if (title.isEmpty) return null;

    // Subtitle row: "Album • Artist • Year" (or "Single • Artist • Year").
    var artist = '';
    var year = '';
    if (flex.length > 1) {
      final runs = _columnRuns(flex[1]);
      for (final r in runs) {
        if (r is! Map) continue;
        final text = (r['text'] ?? '').toString().trim();
        if (text.isEmpty || text == '•') continue;
        if (_pageType(r) == 'MUSIC_PAGE_TYPE_ARTIST') {
          if (artist.isEmpty) artist = text;
        } else if (_yearRe.hasMatch(text)) {
          year = text;
        }
      }
      // Fallback when the artist run carries no pageType: take the first run
      // that isn't the type label ("Album"/"Single"/"EP") or the year.
      if (artist.isEmpty) {
        for (final r in runs) {
          if (r is! Map) continue;
          final text = (r['text'] ?? '').toString().trim();
          if (text.isEmpty || text == '•' || _yearRe.hasMatch(text)) continue;
          final low = text.toLowerCase();
          if (low == 'album' || low == 'single' || low == 'ep') continue;
          artist = text;
          break;
        }
      }
    }

    return YtMusicAlbum(
      browseId: browseId,
      title: title,
      artist: artist,
      year: year,
      thumbnail: _largestThumb(item['thumbnail']),
    );
  }

  static YtMusicAlbumDetail? _parseAlbumDetail(dynamic data, String browseId) {
    // ── Header: title / artist / year / cover ──
    final headers = <dynamic>[];
    _collect(data, 'musicResponsiveHeaderRenderer', headers); // current shape
    if (headers.isEmpty) {
      _collect(data, 'musicDetailHeaderRenderer', headers); // legacy shape
    }

    var title = '';
    var artist = '';
    var year = '';
    var cover = '';
    if (headers.isNotEmpty && headers.first is Map) {
      final h = headers.first as Map;
      title = _runsText(h['title']);
      // Newer header exposes the artist as `straplineTextOne`.
      artist = _runsText(h['straplineTextOne']);
      final subRuns = h['subtitle']?['runs'];
      if (subRuns is List) {
        for (final r in subRuns) {
          if (r is! Map) continue;
          final text = (r['text'] ?? '').toString().trim();
          if (_yearRe.hasMatch(text)) year = text;
          if (artist.isEmpty && _pageType(r) == 'MUSIC_PAGE_TYPE_ARTIST') {
            artist = text;
          }
        }
      }
      cover = _largestThumb(h['thumbnail']);
    }

    // ── Tracks ── (album rows are musicResponsiveListItemRenderer inside the
    // track shelf; related-album carousels use musicTwoRowItemRenderer, so they
    // aren't picked up here).
    final items = <dynamic>[];
    _collect(data, 'musicResponsiveListItemRenderer', items);
    final tracks = <YtMusicSong>[];
    final seen = <String>{};
    for (final it in items) {
      if (it is! Map) continue;
      final t = _parseTrackRow(it, cover, artist);
      if (t != null && seen.add(t.videoId)) tracks.add(t);
    }

    if (title.isEmpty && tracks.isEmpty) return null;

    return YtMusicAlbumDetail(
      browseId: browseId,
      title: title,
      artist: artist,
      year: year,
      thumbnail: cover,
      tracks: tracks,
    );
  }

  /// Parses one track row from an album or playlist page (both use
  /// `musicResponsiveListItemRenderer`). Album rows frequently omit their own
  /// thumbnail (they share the album cover) and list the artist as plain text,
  /// so both fall back to [cover] / [albumArtist]; playlist rows normally carry
  /// their own and simply ignore the fallbacks.
  static YtMusicSong? _parseTrackRow(
      Map item, String cover, String albumArtist) {
    // videoId — first watchEndpoint, else the row's playlistItemData.
    final watch = <dynamic>[];
    _collect(item, 'watchEndpoint', watch);
    String? videoId;
    for (final w in watch) {
      if (w is Map && w['videoId'] is String) {
        videoId = w['videoId'] as String;
        break;
      }
    }
    if (videoId == null || videoId.isEmpty) {
      final pid = item['playlistItemData']?['videoId'];
      if (pid is String && pid.isNotEmpty) videoId = pid;
    }
    if (videoId == null || videoId.isEmpty) return null;

    final flex = item['flexColumns'];
    if (flex is! List || flex.isEmpty) return null;

    final title = _columnText(flex[0]);
    if (title.isEmpty) return null;

    // Artists — prefer ARTIST-typed runs; else the first real artist run
    // (never type labels like "Song"/"Video", separators, durations, or counts).
    final artists = <String>[];
    if (flex.length > 1) {
      artists.addAll(_extractArtistsFromRuns(_columnRuns(flex[1])));
    }
    if (artists.isEmpty && albumArtist.isNotEmpty && !isNonArtistLabel(albumArtist)) {
      artists.add(albumArtist.trim());
    }

    // Duration — album rows carry it in fixedColumns; fall back to any flex run.
    var duration = '';
    final fixed = item['fixedColumns'];
    if (fixed is List) {
      for (final c in fixed) {
        final t = _fixedColumnText(c).trim();
        if (_durationRe.hasMatch(t)) {
          duration = t;
          break;
        }
      }
    }
    if (duration.isEmpty) {
      for (final c in flex) {
        for (final r in _columnRuns(c)) {
          if (r is! Map) continue;
          final t = (r['text'] ?? '').toString().trim();
          if (_durationRe.hasMatch(t)) {
            duration = t;
            break;
          }
        }
        if (duration.isNotEmpty) break;
      }
    }

    var thumbnail = _largestThumb(item['thumbnail']);
    if (thumbnail.isEmpty) thumbnail = cover;

    return YtMusicSong(
      videoId: videoId,
      title: title,
      artists: artists,
      album: '',
      thumbnail: thumbnail,
      duration: duration,
    );
  }

  /// Largest (last) thumbnail URL anywhere under [node], or '' if none.
  static String _largestThumb(dynamic node) {
    final lists = <dynamic>[];
    _collect(node ?? const {}, 'thumbnails', lists);
    for (final list in lists) {
      if (list is List && list.isNotEmpty && list.last is Map) {
        final url = (list.last['url'] ?? '').toString();
        if (url.isNotEmpty) return url;
      }
    }
    return '';
  }

  static String _fixedColumnText(dynamic column) {
    if (column is! Map) return '';
    final runs = column['musicResponsiveListItemFixedColumnRenderer']?['text']
        ?['runs'];
    if (runs is List && runs.isNotEmpty && runs.first is Map) {
      return (runs.first['text'] ?? '').toString();
    }
    return '';
  }

  static List<dynamic> _columnRuns(dynamic column) {
    if (column is! Map) return const [];
    final runs = column['musicResponsiveListItemFlexColumnRenderer']?['text']
        ?['runs'];
    return runs is List ? runs : const [];
  }

  static String _columnText(dynamic column) {
    final runs = _columnRuns(column);
    if (runs.isNotEmpty && runs.first is Map) {
      return (runs.first['text'] ?? '').toString();
    }
    return '';
  }

  static const Set<String> _nonArtistLabels = {
    'song',
    'video',
    'music video',
    'single',
    'ep',
    'album',
    'playlist',
    'podcast',
    'episode',
  };

  static final RegExp _separatorOnlyRe = RegExp(r'^[\s•·\-–—|/,&+]+$');
  static final RegExp _playsViewsRe =
      RegExp(r'^\d[\d.,]*\s*[KMB]?\s*(plays?|views?)$', caseSensitive: false);
  static final RegExp _yearOnlyRe = RegExp(r'^\d{4}$');

  /// Returns true when [text] is a YouTube Music type label (`Song`, `Video`),
  /// separator (`•`), duration, play/view count, or year — never an artist.
  static bool isNonArtistLabel(String text) {
    final t = text.trim();
    if (t.isEmpty) return true;
    if (_separatorOnlyRe.hasMatch(t)) return true;
    if (_nonArtistLabels.contains(t.toLowerCase())) return true;
    if (_durationRe.hasMatch(t)) return true;
    if (_playsViewsRe.hasMatch(t)) return true;
    if (_yearOnlyRe.hasMatch(t)) return true;
    return false;
  }

  /// Strips non-artist metadata labels (`Song`, `Video`, `•`, etc.) so
  /// saved/cached entries never display a type label as the artist.
  static String cleanArtistLabel(String artist) {
    final trimmed = artist.trim();
    if (isNonArtistLabel(trimmed)) return '';
    if (trimmed.contains('•')) {
      final parts = trimmed
          .split('•')
          .map((p) => p.trim())
          .where((p) => !isNonArtistLabel(p))
          .toList();
      return parts.join(', ');
    }
    return trimmed;
  }

  static List<String> _extractArtistsFromRuns(List<dynamic> runs) {
    final typed = <String>[];
    for (final r in runs) {
      if (r is! Map) continue;
      final text = (r['text'] ?? '').toString().trim();
      if (isNonArtistLabel(text)) continue;
      if (_pageType(r) == 'MUSIC_PAGE_TYPE_ARTIST') typed.add(text);
    }
    if (typed.isNotEmpty) return typed;

    for (final r in runs) {
      if (r is! Map) continue;
      final pageType = _pageType(r);
      if (pageType == 'MUSIC_PAGE_TYPE_ALBUM' ||
          pageType == 'MUSIC_PAGE_TYPE_PLAYLIST') {
        continue;
      }
      final text = (r['text'] ?? '').toString().trim();
      if (isNonArtistLabel(text)) continue;
      return [text];
    }
    return const [];
  }

  static String? _pageType(Map run) {
    final cfg = run['navigationEndpoint']?['browseEndpoint']
            ?['browseEndpointContextSupportedConfigs']
        ?['browseEndpointContextMusicConfig'];
    if (cfg is Map) return cfg['pageType'] as String?;
    return null;
  }

  /// Fetches the signed-in user's real YouTube Music listening history
  /// (`browseId: 'FEmusic_history'`). Returns `null` when signed out or when
  /// the request fails; returns an empty list if history is empty/paused.
  static Future<List<YtHistorySection>?> fetchListeningHistory({
    int maxPages = 3,
  }) async {
    if (!YtAuthService.instance.isSignedIn.value) return null;

    final firstBody = await _postBrowseAuthed({'browseId': 'FEmusic_history'});
    if (firstBody == null) return null;

    final merged = <String, List<YtHistoryItem>>{};
    final order = <String>[];

    void addSections(List<YtHistorySection> pageSections) {
      for (final section in pageSections) {
        if (section.items.isEmpty) continue;
        final existing = merged[section.title];
        if (existing == null) {
          merged[section.title] = List<YtHistoryItem>.from(section.items);
          order.add(section.title);
        } else {
          existing.addAll(section.items);
        }
      }
    }

    var currentBody = firstBody;
    for (var page = 0; page < maxPages; page++) {
      final parsed = parseListeningHistoryResponse(currentBody);
      addSections(parsed.sections);
      final token = parsed.continuation;
      if (token == null || token.isEmpty || page == maxPages - 1) break;
      final nextBody = await _postBrowseAuthed({'continuation': token});
      if (nextBody == null) break;
      currentBody = nextBody;
    }

    return order
        .map((t) => YtHistorySection(title: t, items: merged[t]!))
        .toList();
  }

  /// Pure parser for an InnerTube `FEmusic_history` (or continuation) JSON body.
  static ({List<YtHistorySection> sections, String? continuation})
      parseListeningHistoryResponse(dynamic body) {
    if (body is! Map) return (sections: const [], continuation: null);

    dynamic sectionList;
    final tabs =
        body['contents']?['singleColumnBrowseResultsRenderer']?['tabs'];
    if (tabs is List && tabs.isNotEmpty) {
      sectionList = tabs[0]?['tabRenderer']?['content']?['sectionListRenderer'];
    }
    sectionList ??= body['continuationContents']?['sectionListContinuation'];
    if (sectionList is! Map) return (sections: const [], continuation: null);

    String? continuation;
    final conts = sectionList['continuations'];
    if (conts is List && conts.isNotEmpty) {
      continuation = conts[0]?['nextContinuationData']?['continuation']
          as String?;
    }

    final contents = sectionList['contents'];
    if (contents is! List) {
      return (sections: const [], continuation: continuation);
    }

    final sections = <YtHistorySection>[];
    for (final entry in contents) {
      if (entry is! Map) continue;
      final shelf = entry['musicShelfRenderer'];
      if (shelf is! Map) continue;

      final title = _runsText(shelf['title']).trim();
      final shelfTitle = title.isEmpty ? 'Recent' : title;
      final items = <YtHistoryItem>[];

      final rawItems = shelf['contents'];
      if (rawItems is List) {
        for (final row in rawItems) {
          final r = row is Map ? row['musicResponsiveListItemRenderer'] : null;
          if (r is! Map) continue;
          final parsed = _parseHistoryItem(r);
          if (parsed != null) items.add(parsed);
        }
      }

      if (items.isNotEmpty) {
        sections.add(YtHistorySection(title: shelfTitle, items: items));
      }
    }

    return (sections: sections, continuation: continuation);
  }

  static YtHistoryItem? _parseHistoryItem(Map r) {
    final videoId = (r['playlistItemData']?['videoId'] as String?) ??
        (r['overlay']?['musicItemThumbnailOverlayRenderer']?['content']
                ?['musicPlayButtonRenderer']?['playNavigationEndpoint']
            ?['watchEndpoint']?['videoId'] as String?) ??
        (r['navigationEndpoint']?['watchEndpoint']?['videoId'] as String?) ??
        '';
    if (videoId.isEmpty) return null;

    final flexCols = r['flexColumns'];
    if (flexCols is! List || flexCols.isEmpty) return null;

    final titleRuns =
        flexCols[0]?['musicResponsiveListItemFlexColumnRenderer']?['text']
            ?['runs'];
    final title = _runsText({'runs': titleRuns}).trim();
    if (title.isEmpty) return null;

    var artist = '';
    var duration = '';
    if (flexCols.length > 1) {
      final subRuns =
          flexCols[1]?['musicResponsiveListItemFlexColumnRenderer']?['text']
              ?['runs'];
      if (subRuns is List) {
        final artistNames = _extractArtistsFromRuns(subRuns);
        if (artistNames.isNotEmpty) {
          artist = cleanArtistLabel(artistNames.join(', '));
        }
        for (final run in subRuns) {
          if (run is! Map) continue;
          final t = (run['text'] ?? '').toString().trim();
          if (RegExp(r'^\d+:\d{2}(:\d{2})?$').hasMatch(t)) {
            duration = t;
          }
        }
      }
    }

    if (duration.isEmpty) {
      final fixedCols = r['fixedColumns'];
      if (fixedCols is List && fixedCols.isNotEmpty) {
        final fText =
            fixedCols[0]?['musicResponsiveListItemFixedColumnRenderer']?['text'];
        final candidate = _runsText(fText).trim();
        if (RegExp(r'^\d+:\d{2}(:\d{2})?$').hasMatch(candidate)) {
          duration = candidate;
        }
      }
    }

    var thumbnail = '';
    final thumbs =
        r['thumbnail']?['musicThumbnailRenderer']?['thumbnail']?['thumbnails'];
    if (thumbs is List && thumbs.isNotEmpty) {
      final last = thumbs.last;
      if (last is Map && last['url'] is String) {
        thumbnail = last['url'] as String;
      }
    }

    return YtHistoryItem(
      videoId: videoId,
      title: title,
      artist: artist.isEmpty ? 'Unknown artist' : artist,
      thumbnail: thumbnail,
      duration: duration,
    );
  }
}

/// One chronological group from YouTube Music `FEmusic_history` (e.g. "Today").
class YtHistorySection {
  final String title;
  final List<YtHistoryItem> items;

  const YtHistorySection({
    required this.title,
    required this.items,
  });
}

/// One played track entry returned by YouTube Music `FEmusic_history`.
class YtHistoryItem {
  final String videoId;
  final String title;
  final String artist;
  final String thumbnail;
  final String duration;

  const YtHistoryItem({
    required this.videoId,
    required this.title,
    required this.artist,
    required this.thumbnail,
    required this.duration,
  });
}

class _HomeSongCandidate {
  final YtMusicSong song;
  final bool isExplicitAudio;
  final bool isVideoOnly;

  const _HomeSongCandidate({
    required this.song,
    required this.isExplicitAudio,
    required this.isVideoOnly,
  });
}

class _TwoRowParseResult {
  final YtHomeCard? card;
  final _HomeSongCandidate? song;

  const _TwoRowParseResult({this.card, this.song});
}
