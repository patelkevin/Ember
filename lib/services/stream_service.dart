// stream_service.dart
// Resolves a video ID into playable audio stream formats.
//
// ── Why this is shaped the way it is ────────────────────────────────────────
// YouTube now returns HTTP 403 for any stream URL whose `n` query parameter has
// not been correctly deciphered (it used to merely throttle). Deciphering `n`
// means executing YouTube's player JavaScript, which we do not want to do
// on-device.
//
// The way out is to use clients that never emit an `n` parameter at all:
// VISIONOS (Apple Vision Pro) and ANDROID_VR (Quest) hand back direct,
// ready-to-play URLs. Metrolist and Musify independently converged on the same
// choice, which is a good sign it is the durable one.
//
// PRIMARY path — call youtubei `/player` ourselves with those clients:
//   • one small `sw.js_data` fetch for visitorData (cached by the caller, see
//     MyAudioHandler.checkNGetUrl) plus one `/player` POST
//   • NO 1.2 MB watch-page download, so it is fast and easy on rate limits
//   • the response carries per-format `loudnessDb`, which volume_mixer.dart
//     needs — youtube_explode_dart does not expose it
//   • visitorData is what stops YouTube answering LOGIN_REQUIRED; without it
//     many tracks fail even though the client itself is accepted
//
// FALLBACK path — youtube_explode_dart. It fetches the watch page, so it
// carries a fuller session and can recover tracks the direct path cannot. It is
// slower and yields no loudness (normalization degrades to a no-op for those
// tracks, which volume_mixer already handles), so it is genuinely a fallback.
//
// If playback breaks again, suspect in this order: (1) the client version
// strings below have gone stale — refresh them from Metrolist's
// YouTubeClient.kt or Musify's youtube_explode_dart fork; (2) YouTube started
// requiring a PO token for these clients too; (3) the `n` situation changed.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:youtube_explode_dart/youtube_explode_dart.dart' as yed;

import '../util/log.dart';
import 'client_health.dart';
import 'error_log_service.dart';
import 'stream_race.dart';

// ── youtubei clients ────────────────────────────────────────────────────────

/// A youtubei client context. Only clients needing neither signature
/// deciphering nor a PO token belong here — anything else yields URLs we cannot
/// play. The ordering below is Metrolist's, which is field-proven.
class _YtClient {
  final String name;
  final String version;
  final String id;
  final String userAgent;
  final String osName;
  final String osVersion;
  final String deviceMake;
  final String deviceModel;
  final int? androidSdkVersion;

  const _YtClient({
    required this.name,
    required this.version,
    required this.id,
    required this.userAgent,
    required this.osName,
    required this.osVersion,
    required this.deviceMake,
    required this.deviceModel,
    this.androidSdkVersion,
  });

  Map<String, dynamic> context(String? visitorData) => {
        'clientName': name,
        'clientVersion': version,
        'deviceMake': deviceMake,
        'deviceModel': deviceModel,
        'userAgent': userAgent,
        'osName': osName,
        'osVersion': osVersion,
        'hl': 'en',
        'timeZone': 'UTC',
        'utcOffsetMinutes': 0,
        if (androidSdkVersion != null) 'androidSdkVersion': androidSdkVersion,
        if (visitorData != null) 'visitorData': visitorData,
      };
}

const _visionOsUserAgent =
    'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 '
    '(KHTML, like Gecko) Version/26.0 Safari/605.1.15';

const _visionOs = _YtClient(
  name: 'VISIONOS',
  version: '1.02',
  id: '101',
  userAgent: _visionOsUserAgent,
  osName: 'visionOS',
  osVersion: '26.5.23O471',
  deviceMake: 'Apple',
  deviceModel: 'RealityDevice17,1',
);

// Single active ANDROID_VR build (retired 1.43.32 removed after YouTube
// began rejecting it with LOGIN_REQUIRED).
const _androidVr165 = _YtClient(
  name: 'ANDROID_VR',
  version: '1.65.10',
  id: '28',
  userAgent: 'com.google.android.apps.youtube.vr.oculus/1.65.10 '
      '(Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip',
  osName: 'Android',
  osVersion: '12L',
  deviceMake: 'Oculus',
  deviceModel: 'Quest 3',
  androidSdkVersion: 32,
);

// Retired ANDROID_VR 1.43.32 removed (YouTube now rejects it with
// LOGIN_REQUIRED). Keep only live clients in priority order.
const _clientChain = [_visionOs, _androidVr165];

const _playerUrl =
    'https://www.youtube.com/youtubei/v1/player?prettyPrint=false';

class StreamProvider {
  final bool playable;
  final List<Audio>? audioFormats;
  final String statusMSG;

  /// Raw playabilityStatus from the last client that refused the video
  /// ('UNPLAYABLE', 'LOGIN_REQUIRED', …), or '' when the failure wasn't a
  /// refusal. [statusMSG] is user-facing prose and is deliberately lossy —
  /// when the direct chain says UNPLAYABLE but the fallback then trips a rate
  /// limit, statusMSG describes the rate limit and the real cause is gone.
  /// Callers that need to *act* on the cause (see TrackRematchService) must
  /// read this instead.
  final String lastStatus;

  /// visitorData actually used for this fetch, so the caller can cache it and
  /// hand it back next time instead of re-fetching sw.js_data every track.
  final String? visitorData;

  /// Identifier of the client that produced [audioFormats] (e.g.
  /// `'VISIONOS 1.02'`, `'ANDROID_VR 1.65.10'`, or `'explode'`), and the
  /// matching `User-Agent` header ExoPlayer should send when fetching the
  /// stream URL.
  final String? clientId;
  final String? userAgent;

  /// Updated per-session client health snapshot to merge back on the main
  /// isolate after `Isolate.run` completes.
  final Map<String, Object?>? healthMap;

  StreamProvider({
    required this.playable,
    this.audioFormats,
    this.statusMSG = '',
    this.lastStatus = '',
    this.visitorData,
    this.clientId,
    this.userAgent,
    this.healthMap,
  });

  /// Persistent keep-alive HTTP client reused across `/player`, watch-page
  /// session fetches, URL probes, prefix preloading, and proxy Range chunks
  /// so all requests share the same socket pool and IP family.
  static http.Client _httpClient = http.Client();

  /// Read-only accessor for the shared keep-alive HTTP client.
  static http.Client get sharedHttpClient => _httpClient;

  /// Cached watch-page session (`visitorData`, `STS`, `cookie`). Fetched once
  /// and reused across tracks; refreshed only after a refusal or network change.
  static _WatchSession? _cachedWatchSession;
  static const Duration sessionTtl = Duration(hours: 6);

  /// Exports anonymous watch-page session fields (never cookies) for Hive
  /// persistence across restarts.
  static Map<String, Object?>? exportSessionMap({DateTime? now}) {
    final s = _cachedWatchSession;
    if (s == null || (s.visitorData == null && s.sts == null)) return null;
    return {
      if (s.visitorData != null) 'visitorData': s.visitorData,
      if (s.sts != null) 'sts': s.sts,
      'savedAtMs': (now ?? DateTime.now()).millisecondsSinceEpoch,
    };
  }

  /// Restores a previously exported session if younger than [sessionTtl].
  /// Returns `true` when restored.
  static bool restoreSessionMap(Map<Object?, Object?>? map, {DateTime? now}) {
    if (map == null) return false;
    final savedAtMs = map['savedAtMs'];
    if (savedAtMs is! int) return false;
    final age = (now ?? DateTime.now())
        .difference(DateTime.fromMillisecondsSinceEpoch(savedAtMs));
    if (age.isNegative || age >= sessionTtl) return false;
    final visitor = map['visitorData'] as String?;
    final sts = map['sts'] as String?;
    if ((visitor == null || visitor.isEmpty) && (sts == null || sts.isEmpty)) {
      return false;
    }
    _cachedWatchSession = _WatchSession(visitorData: visitor, sts: sts);
    return true;
  }

  /// True when a googlevideo URL's `expire=` epoch timestamp is past or within
  /// [safetyMargin] of expiring. Returns `false` when no `expire=` param exists.
  static bool isStreamUrlExpired(
    String url, {
    DateTime? now,
    Duration safetyMargin = const Duration(minutes: 2),
  }) {
    final uri = Uri.tryParse(url);
    final raw = uri?.queryParameters['expire'];
    if (raw == null) return false;
    final epochSec = int.tryParse(raw);
    if (epochSec == null || epochSec <= 0) return false;
    final expiresAt = DateTime.fromMillisecondsSinceEpoch(epochSec * 1000);
    return !(now ?? DateTime.now()).add(safetyMargin).isBefore(expiresAt);
  }

  /// Non-blocking DNS + TLS warmup to YouTube API host after first frame.
  static Future<void> warmConnections() async {
    try {
      await _httpClient
          .head(Uri.parse('https://www.youtube.com/generate_204'))
          .timeout(const Duration(seconds: 3));
    } catch (_) {
      // Best-effort warmup — ignore offline / timeout quietly.
    }
  }

  /// Reset persistent HTTP connections and cached watch session on network change.
  static void resetNetworkState() {
    try {
      _httpClient.close();
    } catch (e) {
      logD('stream', 'resetNetworkState close failed (${e.runtimeType})');
    }
    _httpClient = http.Client();
    _cachedWatchSession = null;
  }

  /// Active direct client IDs in resolution order (exposed for unit tests).
  static List<String> get clientIds =>
      _clientChain.map((c) => '${c.name} ${c.version}').toList(growable: false);

  /// Warm the cached watch-page session once in the background at startup.
  static Future<void> warmSession(String seedVideoId) async {
    if (_cachedWatchSession != null || seedVideoId.isEmpty) return;
    _cachedWatchSession = await _fetchWatchSession(seedVideoId);
  }

  /// Resolve [videoId]. Uses per-session client health, cached watch session,
  /// persistent keep-alive HTTP client, `Range: bytes=0-1` pre-validation, and
  /// a 1.5s hedged race between the top two eligible routes.
  static Future<StreamProvider> fetch(
    String videoId, {
    String? visitorData,
    Set<String> skipClients = const {},
    Map<String, Object?>? healthMap,
    bool validateUrl = true,
    Duration hedgeDelay = const Duration(milliseconds: 1500),
  }) async {
    final effectiveHedgeDelay = hedgeDelay;
    final health = ClientHealthTracker()..applyMap(healthMap);
    final allClientIds = <String>[
      ..._clientChain.map((c) => '${c.name} ${c.version}'),
      'explode',
    ];
    final ordered = health.orderClients(
      allClientIds,
      alwaysInclude: const {'explode'},
      skipClients: skipClients,
    );

    logD(
      'stream',
      'fetch($videoId): order=$ordered'
          '${skipClients.isNotEmpty ? " (skipping $skipClients)" : ""}',
    );

    var visitor = visitorData ?? _cachedWatchSession?.visitorData;
    var lastStatus = '';
    var sawSocketError = false;

    Future<StreamProvider?> tryRoute(
      String cid, {
      required bool refreshSession,
      HedgeCancelToken? cancelToken,
    }) async {
      if (cancelToken?.isCancelled ?? false) return null;
      if (cid == 'explode') {
        if (lastStatus == 'UNPLAYABLE') return null;
        final res = await _fetchViaExplode(videoId, visitor, lastStatus);
        if (!res.playable) {
          health.recordFailure('explode');
          return null;
        }
        final ranked = res.rankedFormats;
        final bestUrl = ranked.isNotEmpty ? ranked.first.url : '';
        if (validateUrl && bestUrl.isNotEmpty) {
          final ok = await StreamUrlValidator.validate(
            bestUrl,
            userAgent: res.userAgent,
            clientId: 'explode',
            contentLength: ranked.first.size,
            client: _httpClient,
          );
          if (!ok) {
            health.recordFailure('explode');
            return null;
          }
        }
        health.recordSuccess('explode');
        return StreamProvider(
          playable: true,
          statusMSG: 'OK',
          audioFormats: res.audioFormats,
          visitorData: res.visitorData ?? visitor,
          clientId: 'explode',
          userAgent: res.userAgent,
          healthMap: health.toMap(),
        );
      }

      final client = _clientChain.firstWhere(
        (c) => '${c.name} ${c.version}' == cid,
      );

      try {
        var session = refreshSession ? null : _cachedWatchSession;
        if (session == null) {
          session = await _fetchWatchSession(videoId);
          if (session != null) _cachedWatchSession = session;
        }
        final effectiveVisitor = session?.visitorData ?? visitor;
        if (effectiveVisitor != null) visitor = effectiveVisitor;

        final formats = await _playerFormats(
          videoId,
          client,
          effectiveVisitor,
          watchSession: session,
        );
        if (formats.isEmpty) {
          health.recordFailure(cid);
          return null;
        }
        final candidate = StreamProvider(
          playable: true,
          statusMSG: 'OK',
          audioFormats: formats,
          visitorData: effectiveVisitor,
          clientId: cid,
          userAgent: client.userAgent,
        );
        final ranked = candidate.rankedFormats;
        final bestUrl = ranked.isNotEmpty ? ranked.first.url : '';
        if (validateUrl && bestUrl.isNotEmpty) {
          final ok = await StreamUrlValidator.validate(
            bestUrl,
            userAgent: client.userAgent,
            clientId: cid,
            contentLength: ranked.first.size,
            client: _httpClient,
          );
          if (!ok) {
            // If cached session got a 403, refresh once before giving up on this client.
            if (!refreshSession) {
              logD('stream', 'fetch($videoId): $cid probe rejected — refreshing session once');
              final fresh = await _fetchWatchSession(videoId);
              if (fresh != null) {
                _cachedWatchSession = fresh;
                final retryFormats = await _playerFormats(
                  videoId,
                  client,
                  fresh.visitorData ?? effectiveVisitor,
                  watchSession: fresh,
                );
                if (retryFormats.isNotEmpty) {
                  final retryCand = StreamProvider(
                    playable: true,
                    statusMSG: 'OK',
                    audioFormats: retryFormats,
                    visitorData: fresh.visitorData ?? effectiveVisitor,
                    clientId: cid,
                    userAgent: client.userAgent,
                  );
                  final retryBest = retryCand.rankedFormats;
                  final retryOk = retryBest.isEmpty ||
                      await StreamUrlValidator.validate(
                        retryBest.first.url,
                        userAgent: client.userAgent,
                        clientId: cid,
                        contentLength: retryBest.first.size,
                        client: _httpClient,
                      );
                  if (retryOk) {
                    health.recordSuccess(cid);
                    return StreamProvider(
                      playable: true,
                      statusMSG: 'OK',
                      audioFormats: retryFormats,
                      visitorData: fresh.visitorData ?? effectiveVisitor,
                      clientId: cid,
                      userAgent: client.userAgent,
                      healthMap: health.toMap(),
                    );
                  }
                }
              }
            }
            health.recordFailure(cid);
            logD('stream', 'fetch($videoId): $cid failed pre-validate — falling through');
            unawaited(ErrorLogService.instance.recordPlaybackFailure(
              videoId: videoId,
              route: cid,
              step: 'probe',
              detail: 'pre-validate rejected',
            ));
            return null;
          }
        }
        health.recordSuccess(cid);
        logD(
            'stream',
            'fetch($videoId): OK via $cid — ${formats.length} audio formats '
                '(itags: ${formats.map((e) => e.itag).toList()})');
        return StreamProvider(
          playable: true,
          statusMSG: 'OK',
          audioFormats: formats,
          visitorData: effectiveVisitor,
          clientId: cid,
          userAgent: client.userAgent,
          healthMap: health.toMap(),
        );
      } on _PlayerStatusException catch (e) {
        lastStatus = e.status;
        if (e.status == 'LOGIN_REQUIRED') {
          // Clear cached session so the next attempt refreshes it.
          _cachedWatchSession = null;
        }
        health.recordFailure(cid);
        logD('stream', 'fetch($videoId): $cid -> ${e.status}');
        unawaited(ErrorLogService.instance.recordPlaybackFailure(
          videoId: videoId,
          route: cid,
          step: e.status,
          detail: 'player status rejected',
        ));
        return null;
      } on SocketException catch (e) {
        sawSocketError = true;
        unawaited(ErrorLogService.instance.recordPlaybackFailure(
          videoId: videoId,
          route: cid,
          step: ErrorLogService.classifyStep(e),
          detail: 'socket error',
        ));
        return null;
      } catch (e) {
        health.recordFailure(cid);
        logD('stream', 'fetch($videoId): $cid failed — ${e.runtimeType}: $e');
        unawaited(ErrorLogService.instance.recordPlaybackFailure(
          videoId: videoId,
          route: cid,
          step: ErrorLogService.classifyStep(e),
          detail: 'route failed',
        ));
        return null;
      }
    }

    if (ordered.length >= 2) {
      final pToken = HedgeCancelToken();
      final sToken = HedgeCancelToken();
      final winner = await hedgeRace<StreamProvider>(
        primary: () =>
            tryRoute(ordered[0], refreshSession: false, cancelToken: pToken),
        secondary: () =>
            tryRoute(ordered[1], refreshSession: false, cancelToken: sToken),
        primaryToken: pToken,
        secondaryToken: sToken,
        delay: effectiveHedgeDelay,
      );
      if (winner != null) return winner;
      if (sawSocketError) {
        return StreamProvider(
          playable: false,
          statusMSG: 'Network error',
          lastStatus: lastStatus,
          visitorData: visitor,
          healthMap: health.toMap(),
        );
      }
      for (final cid in ordered.skip(2)) {
        final res = await tryRoute(cid, refreshSession: false);
        if (res != null) return res;
      }
    } else if (ordered.length == 1) {
      final res = await tryRoute(ordered[0], refreshSession: false);
      if (res != null) return res;
    }

    if (lastStatus == 'UNPLAYABLE') {
      unawaited(ErrorLogService.instance.recordPlaybackFailure(
        videoId: videoId,
        route: 'all',
        step: 'UNPLAYABLE',
        detail: 'no playable route',
      ));
      return StreamProvider(
        playable: false,
        statusMSG: 'This track is unavailable',
        lastStatus: lastStatus,
        visitorData: visitor,
        healthMap: health.toMap(),
      );
    }
    unawaited(ErrorLogService.instance.recordPlaybackFailure(
      videoId: videoId,
      route: 'all',
      step: sawSocketError ? 'connect' : lastStatus,
      detail: sawSocketError ? 'Network error' : "Couldn't play this song",
    ));
    return StreamProvider(
      playable: false,
      statusMSG: sawSocketError ? 'Network error' : "Couldn't play this song",
      lastStatus: lastStatus,
      visitorData: visitor,
      healthMap: health.toMap(),
    );
  }

  /// Lightweight watch-page session matching what youtube_explode_dart sends
  /// (fresh visitorData, Cookie header, and STS signatureTimestamp).
  /// Never logs any extracted values.
  static Future<_WatchSession?> _fetchWatchSession(String videoId) async {
    try {
      final res = await _httpClient.get(
        Uri.parse('https://www.youtube.com/watch?v=$videoId&bpctr=9999999999&has_verified=1'),
        headers: {
          'User-Agent': _visionOsUserAgent,
          'Accept-Language': 'en-US,en;q=0.9',
        },
      ).timeout(const Duration(seconds: 4));
      if (res.statusCode != 200) return null;
      final body = res.body;
      final visitorMatch = RegExp(r'"VISITOR_DATA":"([^"]+)"').firstMatch(body);
      final stsMatch = RegExp(r'"STS":(\d+)').firstMatch(body);
      final setCookie = res.headers['set-cookie'];
      String? cookieHeader;
      if (setCookie != null && setCookie.isNotEmpty) {
        final pairs = RegExp(r'(?:^|,\s*)([^=;,\s]+=[^;,]+)')
            .allMatches(setCookie)
            .map((m) => m.group(1)!)
            .toList();
        if (pairs.isNotEmpty) cookieHeader = pairs.join('; ');
      }
      final session = _WatchSession(
        visitorData: visitorMatch?.group(1),
        sts: stsMatch?.group(1),
        cookie: cookieHeader,
      );
      logD(
        'stream',
        'watchSession($videoId): hasVisitor=${session.visitorData != null} '
            'hasSts=${session.sts != null} hasCookie=${session.cookie != null}',
      );
      return session;
    } catch (e) {
      logD('stream', 'watchSession($videoId): ${e.runtimeType}');
      return null;
    }
  }

  /// One `/player` POST. Throws [_PlayerStatusException] when YouTube refuses
  /// the video (LOGIN_REQUIRED, UNPLAYABLE, …) so the caller tries the next
  /// client.
  static Future<List<Audio>> _playerFormats(
    String videoId,
    _YtClient client,
    String? visitorData, {
    _WatchSession? watchSession,
  }) async {
    final body = <String, dynamic>{
      'context': {'client': client.context(visitorData)},
      'videoId': videoId,
      if (watchSession?.sts != null)
        'playbackContext': {
          'contentPlaybackContext': {
            'html5Preference': 'HTML5_PREF_WANTS',
            'signatureTimestamp': watchSession!.sts!,
          },
        },
    };
    final res = await _httpClient
        .post(
          Uri.parse(_playerUrl),
          headers: {
            'Content-Type': 'application/json',
            'User-Agent': client.userAgent,
            // Match youtube_explode_dart: send string clientName, not numeric id.
            'X-Youtube-Client-Name': client.name,
            'X-Youtube-Client-Version': client.version,
            'Origin': 'https://www.youtube.com',
            'Sec-Fetch-Mode': 'navigate',
            if (visitorData != null) 'X-Goog-Visitor-Id': visitorData,
            if (watchSession?.cookie != null) 'Cookie': watchSession!.cookie!,
          },
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 30));

    if (res.statusCode == 429) {
      throw const _PlayerStatusException('Rate limited');
    }
    if (res.statusCode != 200) {
      throw _PlayerStatusException('HTTP ${res.statusCode}');
    }

    final json = jsonDecode(res.body) as Map<String, dynamic>;
    final status =
        (json['playabilityStatus'] as Map?)?['status']?.toString() ?? 'UNKNOWN';

    final adaptive =
        ((json['streamingData'] as Map?)?['adaptiveFormats'] as List?) ??
            const [];

    final formats = <Audio>[];
    for (final raw in adaptive) {
      if (raw is! Map) continue;
      final mime = raw['mimeType']?.toString() ?? '';
      if (!mime.startsWith('audio')) continue;
      final url = raw['url']?.toString();
      // No `url` means this format is SABR-only (server-side ABR) and cannot be
      // played from a plain URL — skip it rather than crash on it.
      if (url == null || url.isEmpty) continue;

      formats.add(Audio(
        itag: (raw['itag'] as num?)?.toInt() ?? 0,
        audioCodec: mime.contains('mp4a') ? Codec.mp4a : Codec.opus,
        bitrate: (raw['bitrate'] as num?)?.toInt() ?? 0,
        duration: int.tryParse(raw['approxDurationMs']?.toString() ?? '') ?? 0,
        loudnessDb: (raw['loudnessDb'] as num?)?.toDouble() ?? 0.0,
        url: url,
        size: int.tryParse(raw['contentLength']?.toString() ?? '') ?? 0,
      ));
    }

    if (formats.isNotEmpty) {
      final firstUri = Uri.tryParse(formats.first.url);
      final hasN = firstUri?.queryParameters.containsKey('n') ?? false;
      final hasSig = firstUri?.queryParameters.containsKey('sig') ?? false;
      logD(
        'stream',
        '${client.name} ${client.version} ($videoId): status=$status '
            'formats=${formats.length} hasN=$hasN hasSig=$hasSig',
      );
    }
    if (formats.isEmpty && status != 'OK') {
      throw _PlayerStatusException(status);
    }
    return formats;
  }

  /// Fallback resolver — same client preference, but routed through
  /// youtube_explode_dart so the watch page supplies a fuller session.
  static Future<StreamProvider> _fetchViaExplode(
      String videoId, String? visitor, String lastStatus) async {
    final yt = yed.YoutubeExplode();
    try {
      final manifest = await yt.videos.streamsClient.getManifest(
        videoId,
        ytClients: [_explodeVisionOs, yed.YoutubeApiClient.androidVr],
      );
      final audio = manifest.audioOnly;
      logD('stream', 'fetch($videoId): fallback OK — ${audio.length} formats');
      return StreamProvider(
        playable: true,
        statusMSG: 'OK',
        visitorData: visitor,
        clientId: 'explode',
        userAgent: _visionOsUserAgent,
        audioFormats: audio
            .map((e) => Audio(
                  itag: e.tag,
                  audioCodec:
                      e.audioCodec.contains('mp') ? Codec.mp4a : Codec.opus,
                  bitrate: e.bitrate.bitsPerSecond,
                  duration: 0,
                  // Not exposed by youtube_explode_dart. 0 dB means "unknown",
                  // which volume_mixer treats as no attenuation.
                  loudnessDb: 0.0,
                  url: e.url.toString(),
                  size: e.size.totalBytes,
                ))
            .toList(),
      );
    } catch (e, st) {
      logD('stream', 'fetch($videoId): FALLBACK FAILED — ${e.runtimeType}: $e');
      logD('stream', st.toString());
      return StreamProvider(
          playable: false,
          statusMSG: _describe(e, lastStatus),
          lastStatus: lastStatus,
          visitorData: visitor);
    } finally {
      yt.close();
    }
  }

  /// User-facing failure text. Deliberately also covers [Error] and not just
  /// [Exception]: the extraction library can throw TypeError internally when
  /// YouTube changes shape, and "Null check operator used on a null value" is
  /// not something a listener should ever be shown.
  static String _describe(Object e, String lastStatus) {
    if (e is SocketException) return 'Network error';
    if (e is yed.VideoRequiresPurchaseException) {
      return 'This track requires purchase';
    }
    if (e is yed.VideoUnplayableException) {
      return lastStatus == 'LOGIN_REQUIRED'
          ? 'YouTube is asking this device to sign in — try again shortly'
          : 'This track is unavailable';
    }
    if (e is yed.VideoUnavailableException) return 'This track is unavailable';
    if (e is yed.RequestLimitExceededException) {
      return 'Too many requests to YouTube — wait a moment and retry';
    }
    if (e is yed.YoutubeExplodeException) {
      return lastStatus.isNotEmpty
          ? 'Playback source unavailable ($lastStatus)'
          : 'Playback source unavailable';
    }
    // Includes TypeError and friends thrown inside the extraction library.
    return 'Playback source unavailable — try again';
  }

  // ── Quality ranking ───────────────────────────────────────────────────────

  /// All audio formats, deduped to one entry per (codec, kbps) tier and sorted
  /// by bitrate descending — index 0 is the best stream. At equal bitrates Opus
  /// wins (160kbps Opus is perceptually better than 128kbps AAC). YouTube often
  /// returns duplicate/DRC variants at the same bitrate; collapsing them keeps
  /// the user-facing quality list clean.
  List<Audio> get rankedFormats {
    final list = audioFormats;
    if (list == null || list.isEmpty) return const [];
    final seen = <String>{};
    final unique = <Audio>[];
    for (final a in list) {
      final key = '${a.audioCodec}_${(a.bitrate / 1000).round()}';
      if (seen.add(key)) unique.add(a);
    }
    unique.sort((a, b) {
      final cmp = b.bitrate.compareTo(a.bitrate);
      if (cmp != 0) return cmp;
      // Same bitrate: Opus > AAC
      if (a.audioCodec == Codec.opus && b.audioCodec != Codec.opus) return -1;
      if (b.audioCodec == Codec.opus && a.audioCodec != Codec.opus) return 1;
      return 0;
    });
    return unique;
  }

  /// Serialised form used for Hive caching & Isolate return value. Stores the
  /// full ranked format list so the player can offer a per-track quality picker
  /// and pick any tier on demand (not just a pre-baked low/high pair).
  Map<String, dynamic> get hmStreamingData => {
        'playable': playable,
        'statusMSG': statusMSG,
        'lastStatus': lastStatus,
        'formats': rankedFormats.map((a) => a.toJson()).toList(),
        if (visitorData != null) 'visitorData': visitorData,
        if (clientId != null) 'clientId': clientId,
        if (userAgent != null) 'userAgent': userAgent,
        if (healthMap != null) 'healthMap': healthMap,
      };
}

class _WatchSession {
  final String? visitorData;
  final String? sts;
  final String? cookie;
  const _WatchSession({this.visitorData, this.sts, this.cookie});
}

/// VISIONOS for the fallback library, which takes its own client type.
const _explodeVisionOs = yed.YoutubeApiClient({
  'context': {
    'client': {
      'clientName': 'VISIONOS',
      'clientVersion': '1.02',
      'deviceMake': 'Apple',
      'deviceModel': 'RealityDevice17,1',
      'userAgent': _visionOsUserAgent,
      'osName': 'visionOS',
      'osVersion': '26.5.23O471',
      'hl': 'en',
      'timeZone': 'UTC',
      'utcOffsetMinutes': 0,
    },
  },
}, _playerUrl);

/// YouTube refused the video for this client (LOGIN_REQUIRED, UNPLAYABLE, …).
class _PlayerStatusException implements Exception {
  final String status;
  const _PlayerStatusException(this.status);
  @override
  String toString() => 'PlayerStatus($status)';
}

// ── Audio model ────────────────────────────────────────────────────────────

class Audio {
  final int itag;
  final Codec audioCodec;
  final int bitrate;
  final int duration; // milliseconds
  final int size;
  final double loudnessDb;
  final String url;

  Audio({
    required this.itag,
    required this.audioCodec,
    required this.bitrate,
    required this.duration,
    required this.loudnessDb,
    required this.url,
    required this.size,
  });

  Map<String, dynamic> toJson() => {
        'itag': itag,
        'audioCodec': audioCodec.toString(),
        'bitrate': bitrate,
        'loudnessDb': loudnessDb,
        'url': url,
        'approxDurationMs': duration,
        'size': size,
      };

  factory Audio.fromJson(Map<String, dynamic> json) => Audio(
        itag: json['itag'],
        audioCodec: (json['audioCodec'] as String).contains('mp4a')
            ? Codec.mp4a
            : Codec.opus,
        bitrate: json['bitrate'] ?? 0,
        duration: json['approxDurationMs'] ?? 0,
        loudnessDb: (json['loudnessDb'] as num?)?.toDouble() ?? 0.0,
        url: json['url'],
        size: json['size'] ?? 0,
      );
}

enum Codec { mp4a, opus }
