// services/audio_proxy_server.dart
//
// Local loopback HTTP proxy (127.0.0.1:<ephemeral>) that gives ExoPlayer /
// just_audio:
//   - Stage B: instant byte serving from AudioStreamCache for the preloaded
//     first ~1 MiB of upcoming tracks (keyed by videoId).
//   - Stage C: bounded Range-chunk upstream streaming (512 KiB for ANDROID_VR,
//     1 MiB otherwise) so googlevideo delivers at line rate instead of
//     throttling open-ended progressive GETs.
//
// Seeking, pausing, screen-off, and network switches all work seamlessly.
// Never logs URLs, cookies, or tokens.

import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:http/http.dart' as http;

import '../util/log.dart';
import 'audio_stream_cache.dart';
import 'error_log_service.dart';

/// Refreshed upstream stream returned after a mid-stream 403 refusal.
class ProxyRefreshedRoute {
  const ProxyRefreshedRoute({
    required this.url,
    this.userAgent,
    this.clientId,
    this.totalLength,
  });

  final String url;
  final String? userAgent;
  final String? clientId;
  final int? totalLength;
}

class _ProxyRoute {
  const _ProxyRoute({
    required this.url,
    this.userAgent,
    this.clientId,
    this.totalLength,
  });

  final String url;
  final String? userAgent;
  final String? clientId;
  final int? totalLength;
}

class AudioProxyServer {
  AudioProxyServer({
    required this.cache,
    http.Client? client,
    this.ownsClient = true,
    this.onMidStreamRefusal,
    this.networkSignatureProvider,
  }) : _client = client ?? http.Client();

  final AudioStreamCache cache;
  final bool ownsClient;
  final Future<ProxyRefreshedRoute?> Function(
    String videoId,
    String? failedClientId,
  )? onMidStreamRefusal;
  final Future<String?> Function()? networkSignatureProvider;
  http.Client _client;
  HttpServer? _server;
  String? _sessionToken;
  final Map<String, _ProxyRoute> _routes = <String, _ProxyRoute>{};

  static const int _standardChunkBytes = 1024 * 1024; // 1 MiB
  static const int _androidVrChunkBytes = 512 * 1024; // 512 KiB
  static const int _maxRoutes = 24;
  static const int _maxRedirects = 5;

  static String _generateToken() {
    final rng = Random.secure();
    final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  static bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }

  static bool isAllowedUpstreamUri(Uri? uri) {
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return false;
    final h = uri.host.toLowerCase();
    return h == 'googlevideo.com' ||
        h.endsWith('.googlevideo.com') ||
        h == 'youtube.com' ||
        h.endsWith('.youtube.com');
  }

  static int chunkSizeFor(String? clientId) {
    if (clientId != null && clientId.toUpperCase().contains('ANDROID_VR')) {
      return _androidVrChunkBytes;
    }
    return _standardChunkBytes;
  }

  /// Reset upstream keep-alive sockets after a network change.
  void resetHttpClient() {
    if (!ownsClient) return;
    try {
      _client.close();
    } catch (e) {
      logD('proxy', 'resetHttpClient close failed (${e.runtimeType})');
    }
    _client = http.Client();
  }

  /// Swap the borrowed shared HTTP client (called after network reset).
  void updateClient(http.Client client) {
    _client = client;
  }

  bool get isRunning => _server != null;

  Future<void> ensureStarted() async {
    if (_server != null) return;
    _sessionToken ??= _generateToken();
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server!.listen(_handleRequest, onError: (_) {});
    logD('proxy', 'listening on 127.0.0.1:${_server!.port}');
  }

  /// Register [videoId]'s upstream stream URL and return the local proxy URI.
  Future<Uri> registerAndUrl({
    required String videoId,
    required String upstreamUrl,
    String? userAgent,
    String? clientId,
    int? totalLength,
  }) async {
    final parsedUpstream = Uri.tryParse(upstreamUrl);
    if (!isAllowedUpstreamUri(parsedUpstream)) {
      throw const FormatException(
        'Proxy upstream URL must use HTTPS on a YouTube/googlevideo host.',
      );
    }
    await ensureStarted();
    // Refresh insertion order and evict oldest entries when bounded cap is hit.
    _routes.remove(videoId);
    _routes[videoId] = _ProxyRoute(
      url: upstreamUrl,
      userAgent: userAgent,
      clientId: clientId,
      totalLength: totalLength,
    );
    while (_routes.length > _maxRoutes) {
      _routes.remove(_routes.keys.first);
    }
    return Uri.parse(
      'http://127.0.0.1:${_server!.port}/stream/${_sessionToken!}/${Uri.encodeComponent(videoId)}',
    );
  }

  Future<http.StreamedResponse> _sendUpstreamWithRedirects(
    Uri initialUri, {
    required String rangeHeader,
    String? userAgent,
  }) async {
    var current = initialUri;
    for (var hop = 0; hop < _maxRedirects; hop++) {
      if (!isAllowedUpstreamUri(current)) {
        throw const FormatException('Upstream redirected to a disallowed host.');
      }
      final req = http.Request('GET', current)..followRedirects = false;
      req.headers['Range'] = rangeHeader;
      if (userAgent != null && userAgent.isNotEmpty) {
        req.headers['User-Agent'] = userAgent;
      }
      final res = await _client.send(req).timeout(const Duration(seconds: 10));
      final code = res.statusCode;
      if (code == 301 ||
          code == 302 ||
          code == 303 ||
          code == 307 ||
          code == 308) {
        final loc = res.headers['location'];
        final sub = res.stream.listen((_) {});
        unawaited(sub.cancel());
        if (loc == null || loc.isEmpty) {
          throw const HttpException('Upstream redirect missing location.');
        }
        current = current.resolve(loc);
        continue;
      }
      return res;
    }
    throw const HttpException('Too many upstream redirects.');
  }

  Future<void> _handleRequest(HttpRequest req) async {
    final res = req.response;
    res.bufferOutput = false;
    String? videoId;
    _ProxyRoute? route;
    try {
      final segs = req.uri.pathSegments;
      if (segs.length != 3 || segs.first != 'stream') {
        res.statusCode = HttpStatus.notFound;
        await res.close();
        return;
      }
      final expectedToken = _sessionToken;
      if (expectedToken == null ||
          !_constantTimeEquals(segs[1], expectedToken)) {
        res.statusCode = HttpStatus.forbidden;
        await res.close();
        return;
      }
      videoId = Uri.decodeComponent(segs[2]);
      route = _routes[videoId];
      if (route == null) {
        res.statusCode = HttpStatus.notFound;
        await res.close();
        return;
      }

      final rangeHeader = req.headers.value(HttpHeaders.rangeHeader);
      final parsedRange = _parseRange(rangeHeader);
      final reqStart = parsedRange.start;
      final reqEnd = parsedRange.end;

      final rawMeta = await cache.readMeta(videoId);
      final currentNetSig = await networkSignatureProvider?.call();
      final metaNetworkMismatch = rawMeta != null &&
          currentNetSig != null &&
          currentNetSig.isNotEmpty &&
          rawMeta.networkSig != null &&
          rawMeta.networkSig!.isNotEmpty &&
          rawMeta.networkSig != currentNetSig;
      final meta = metaNetworkMismatch ? null : rawMeta;
      final knownTotal = meta?.totalLength ?? route.totalLength;
      final contentType = meta?.contentType ?? 'audio/mp4';

      // Build response headers.
      res.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
      res.headers.set(HttpHeaders.contentTypeHeader, contentType);
      if (parsedRange.hasRange) {
        res.statusCode = HttpStatus.partialContent;
        if (knownTotal != null && knownTotal > 0) {
          final end = (reqEnd != null && reqEnd < knownTotal)
              ? reqEnd
              : knownTotal - 1;
          res.headers.set(
            HttpHeaders.contentRangeHeader,
            'bytes $reqStart-$end/$knownTotal',
          );
          res.contentLength = (end - reqStart) + 1;
        }
      } else {
        res.statusCode = HttpStatus.ok;
        if (knownTotal != null && knownTotal > 0) {
          res.contentLength = knownTotal;
        }
      }

      var cursor = reqStart;
      final targetEnd = (reqEnd != null)
          ? reqEnd
          : (knownTotal != null && knownTotal > 0 ? knownTotal - 1 : null);

      // 1. Serve cached prefix bytes from disk immediately (Stage B).
      if (meta != null && cursor < meta.cachedBytes) {
        final cacheEnd = targetEnd == null
            ? meta.cachedBytes - 1
            : targetEnd.clamp(cursor, meta.cachedBytes - 1);
        final cached = await cache.readPrefix(
          videoId,
          start: cursor,
          endInclusive: cacheEnd,
        );
        if (cached != null && cached.isNotEmpty) {
          res.add(cached);
          cursor += cached.length;
        }
      }

      // 2. Stream remaining bytes upstream in bounded Range chunks (Stage C).
      var activeRoute = route;
      var attemptedRefresh = false;
      var clientClosed = false;
      // Stop draining upstream immediately if the player closes the socket.
      unawaited(res.done.whenComplete(() => clientClosed = true));
      while (!clientClosed && (targetEnd == null || cursor <= targetEnd)) {
        final chunkSize = chunkSizeFor(activeRoute.clientId);
        final chunkEnd = targetEnd == null
            ? cursor + chunkSize - 1
            : (cursor + chunkSize - 1 < targetEnd
                ? cursor + chunkSize - 1
                : targetEnd);

        final upstreamRes = await _sendUpstreamWithRedirects(
          Uri.parse(activeRoute.url),
          rangeHeader: 'bytes=$cursor-$chunkEnd',
          userAgent: activeRoute.userAgent,
        );

        if (upstreamRes.statusCode == 403 || upstreamRes.statusCode == 404) {
          final sub = upstreamRes.stream.listen((_) {});
          unawaited(sub.cancel());
          logD(
            'proxy',
            'upstream(${activeRoute.clientId ?? "unknown"}): HTTP ${upstreamRes.statusCode}',
          );
          unawaited(ErrorLogService.instance.recordPlaybackFailure(
            videoId: videoId,
            route: activeRoute.clientId,
            step: 'HTTP ${upstreamRes.statusCode}',
            detail: 'proxy upstream refused',
          ));
          // Mid-stream 403 recovery: re-resolve once through the next route
          // and retry from the exact cursor byte offset.
          if (upstreamRes.statusCode == 403 &&
              !attemptedRefresh &&
              onMidStreamRefusal != null) {
            attemptedRefresh = true;
            final refreshed = await onMidStreamRefusal!(
              videoId,
              activeRoute.clientId,
            );
            if (refreshed != null && refreshed.url.isNotEmpty) {
              activeRoute = _ProxyRoute(
                url: refreshed.url,
                userAgent: refreshed.userAgent,
                clientId: refreshed.clientId,
                totalLength: refreshed.totalLength ?? activeRoute.totalLength,
              );
              route = activeRoute;
              _routes[videoId] = activeRoute;
              logD(
                'proxy',
                'mid-stream 403 recovered via ${activeRoute.clientId ?? "unknown"} @ byte $cursor',
              );
              continue;
            }
          }
          if (cursor == reqStart) {
            res.statusCode = upstreamRes.statusCode;
          }
          break;
        }

        if (upstreamRes.statusCode != 200 && upstreamRes.statusCode != 206) {
          final sub = upstreamRes.stream.listen((_) {});
          unawaited(sub.cancel());
          unawaited(ErrorLogService.instance.recordPlaybackFailure(
            videoId: videoId,
            route: activeRoute.clientId,
            step: 'HTTP ${upstreamRes.statusCode}',
            detail: 'proxy unexpected status',
          ));
          break;
        }

        var received = 0;
        await for (final chunk in upstreamRes.stream) {
          if (clientClosed) break;
          try {
            res.add(chunk);
          } catch (e) {
            clientClosed = true;
            logD('proxy', 'client write closed (${e.runtimeType})');
            break;
          }
          received += chunk.length;
        }
        if (clientClosed) break;
        cursor += received;

        if (received == 0 || upstreamRes.statusCode == 200) {
          break;
        }
      }

      await res.close();
    } catch (e) {
      logD('proxy', 'request aborted (${e.runtimeType})');
      unawaited(ErrorLogService.instance.recordPlaybackFailure(
        videoId: videoId,
        route: route?.clientId,
        step: ErrorLogService.classifyStep(e),
        detail: 'proxy request failed',
      ));
      try {
        await res.close();
      } catch (closeErr) {
        logD('proxy', 'response close failed (${closeErr.runtimeType})');
      }
    }
  }

  ({bool hasRange, int start, int? end}) _parseRange(String? header) {
    if (header == null || !header.startsWith('bytes=')) {
      return (hasRange: false, start: 0, end: null);
    }
    final m = RegExp(r'^bytes=(\d+)-(\d*)$').firstMatch(header.trim());
    if (m == null) return (hasRange: false, start: 0, end: null);
    final start = int.tryParse(m.group(1)!) ?? 0;
    final endStr = m.group(2);
    final end = (endStr != null && endStr.isNotEmpty) ? int.tryParse(endStr) : null;
    return (hasRange: true, start: start, end: end);
  }

  Future<void> dispose() async {
    _routes.clear();
    if (ownsClient) {
      try {
        _client.close();
      } catch (e) {
        logD('proxy', 'dispose client close failed (${e.runtimeType})');
      }
    }
    await _server?.close(force: true);
    _server = null;
  }
}
