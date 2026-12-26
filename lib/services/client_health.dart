// services/client_health.dart
//
// Per-session stream-client health memory and fast URL pre-validation.
//
// Goals:
//   1. Remember which client last produced a playable URL and which direct
//      clients recently failed (403 / timeout / source error).
//   2. Try the last working client first so uncached songs don't waste
//      seconds retrying broken clients.
//   3. Retry a failed direct client at most once every 10 minutes.
//   4. Reset on app restart (in-memory only) or on network change.
//   5. Pre-validate resolved URLs with Range: bytes=0-1 (2s timeout) using
//      the same User-Agent ExoPlayer will send, so 403s fail over BEFORE
//      starting ExoPlayer.
//
// Never logs URLs, cookies, or tokens.

import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../util/log.dart';
import 'error_log_service.dart';

class ClientHealthTracker {
  static const Duration failedCooldown = Duration(minutes: 10);
  static const Duration persistedTtl = Duration(minutes: 30);

  ClientHealthTracker({DateTime Function()? clock})
      : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;
  String? _lastWorkingClient;
  final Map<String, DateTime> _failedAt = <String, DateTime>{};

  String? get lastWorkingClient => _lastWorkingClient;

  /// Record a verified success for [clientId].
  void recordSuccess(String clientId) {
    if (clientId.isEmpty) return;
    _lastWorkingClient = clientId;
    _failedAt.remove(clientId);
  }

  /// Record a failure (403 / timeout / source error) for [clientId].
  void recordFailure(String clientId) {
    if (clientId.isEmpty) return;
    _failedAt[clientId] = _clock();
    if (_lastWorkingClient == clientId) {
      _lastWorkingClient = null;
    }
  }

  /// True if [clientId] failed within [failedCooldown] (10 minutes).
  bool isCoolingDown(String clientId) {
    final at = _failedAt[clientId];
    if (at == null) return false;
    final elapsed = _clock().difference(at);
    if (elapsed >= failedCooldown) {
      _failedAt.remove(clientId);
      return false;
    }
    return true;
  }

  /// Return [candidates] ordered for the next fetch attempt:
  ///   - Excludes clients currently in cooldown (unless [alwaysInclude] keeps
  ///     a fallback such as `'explode'`).
  ///   - Moves [lastWorkingClient] to the front ONLY if it is a direct client
  ///     (never lets fallback `'explode'` jump ahead of healthy direct clients).
  ///   - Preserves original priority order for the rest.
  List<String> orderClients(
    List<String> candidates, {
    Set<String> alwaysInclude = const {'explode'},
    Set<String> skipClients = const {},
  }) {
    final eligibleDirect = <String>[];
    final eligibleFallback = <String>[];
    for (final c in candidates) {
      if (skipClients.contains(c)) continue;
      if (alwaysInclude.contains(c)) {
        eligibleFallback.add(c);
      } else if (!isCoolingDown(c)) {
        eligibleDirect.add(c);
      }
    }
    final working = _lastWorkingClient;
    if (working != null &&
        !alwaysInclude.contains(working) &&
        eligibleDirect.remove(working)) {
      eligibleDirect.insert(0, working);
    }
    return [...eligibleDirect, ...eligibleFallback];
  }

  /// Clear all remembered health (app restart or network change).
  void reset() {
    _lastWorkingClient = null;
    _failedAt.clear();
  }

  /// Plain-map form suitable for crossing `Isolate.run` or persisting across
  /// app restarts (tagged with [networkSig] and timestamp).
  Map<String, Object?> toMap({String? networkSig}) => {
        'lastWorkingClient': _lastWorkingClient,
        'failedAtMs': _failedAt.map((k, v) => MapEntry(k, v.millisecondsSinceEpoch)),
        if (networkSig != null && networkSig.isNotEmpty) 'networkSig': networkSig,
        'savedAtMs': _clock().millisecondsSinceEpoch,
      };

  /// Restore persisted state only when [currentNetworkSig] matches and the
  /// snapshot is younger than [persistedTtl] (30 min). Returns true if restored.
  bool applyPersistedMap(
    Map<String, Object?>? map, {
    required String currentNetworkSig,
  }) {
    if (map == null) return false;
    final savedNet = map['networkSig'] as String?;
    final savedAtMs = map['savedAtMs'] as int?;
    if (savedNet == null ||
        savedNet.isEmpty ||
        savedNet != currentNetworkSig ||
        savedAtMs == null) {
      reset();
      return false;
    }
    final age = _clock().difference(DateTime.fromMillisecondsSinceEpoch(savedAtMs));
    if (age.isNegative || age >= persistedTtl) {
      reset();
      return false;
    }
    applyMap(map);
    return true;
  }

  /// Restore state from [toMap].
  void applyMap(Map<String, Object?>? map) {
    if (map == null) return;
    _lastWorkingClient = map['lastWorkingClient'] as String?;
    _failedAt.clear();
    final raw = map['failedAtMs'];
    if (raw is Map) {
      for (final entry in raw.entries) {
        final k = entry.key;
        final v = entry.value;
        if (k is String && v is int) {
          _failedAt[k] = DateTime.fromMillisecondsSinceEpoch(v);
        }
      }
    }
  }
}

/// Lightweight network-change detector without adding a native plugin.
/// Compares the sorted set of active non-loopback IP addresses.
class NetworkSignature {
  String? _last;

  static Future<String> compute() async {
    try {
      final ifaces = await NetworkInterface.list(
        includeLoopback: false,
        includeLinkLocal: false,
      );
      final parts = <String>[];
      for (final iface in ifaces) {
        for (final addr in iface.addresses) {
          parts.add('${iface.name}:${addr.address}');
        }
      }
      parts.sort();
      return parts.join('|');
    } catch (_) {
      return '';
    }
  }

  /// Returns `true` if the active network signature changed since last check.
  Future<bool> hasChanged() async {
    final current = await compute();
    final prev = _last;
    _last = current;
    return prev != null && prev != current;
  }
}

/// Fast Range pre-validator using ExoPlayer's headers.
///   - Tracks over 1 MiB + 16 KiB: probes the 1 MiB boundary and reads 16 KiB
///     to catch mid-stream 403s before playback starts (Stage D).
///   - Smaller / unknown-length tracks: probes `Range: bytes=0-1`.
class StreamUrlValidator {
  static const Duration defaultTimeout = Duration(seconds: 2);
  static const int boundaryOffsetBytes = 1024 * 1024; // 1 MiB
  static const int boundaryReadBytes = 16 * 1024; // 16 KiB

  /// Sends a `GET` with the appropriate `Range` header and the same
  /// `User-Agent` ExoPlayer will use. Returns `true` only on HTTP 200 or 206
  /// (with `audio/*` Content-Type when provided) within [timeout].
  /// Never logs URLs, cookies, or tokens.
  static Future<bool> validate(
    String url, {
    String? userAgent,
    String? clientId,
    int? contentLength,
    Duration timeout = defaultTimeout,
    http.Client? client,
  }) async {
    final ownsClient = client == null;
    final httpClient = client ?? http.Client();
    final useBoundary = contentLength != null &&
        contentLength > boundaryOffsetBytes + boundaryReadBytes;
    final rangeHeader = useBoundary
        ? 'bytes=$boundaryOffsetBytes-${boundaryOffsetBytes + boundaryReadBytes - 1}'
        : 'bytes=0-1';
    try {
      final req = http.Request('GET', Uri.parse(url));
      req.headers['Range'] = rangeHeader;
      if (userAgent != null && userAgent.isNotEmpty) {
        req.headers['User-Agent'] = userAgent;
      }
      final streamed = await httpClient.send(req).timeout(timeout);
      final code = streamed.statusCode;
      final ct = streamed.headers['content-type']?.toLowerCase();
      final ctOk = ct == null || ct.isEmpty || ct.startsWith('audio/');
      if ((code != 200 && code != 206) || !ctOk) {
        final sub = streamed.stream.listen((_) {});
        unawaited(sub.cancel());
        logD(
          'health',
          'probe(${clientId ?? "unknown"}): HTTP $code ctOk=$ctOk (reject)',
        );
        unawaited(ErrorLogService.instance.recordPlaybackFailure(
          route: clientId,
          step: 'probe',
          detail: 'HTTP $code ctOk=$ctOk',
        ));
        return false;
      }
      if (useBoundary) {
        var read = 0;
        final sub = streamed.stream.listen((chunk) {
          read += chunk.length;
        });
        await sub.asFuture<void>().timeout(timeout, onTimeout: () {});
        unawaited(sub.cancel());
        final ok = read > 0;
        logD(
          'health',
          'probe(${clientId ?? "unknown"}): HTTP $code @1MiB read=$read (${ok ? "ok" : "reject"})',
        );
        if (!ok) {
          unawaited(ErrorLogService.instance.recordPlaybackFailure(
            route: clientId,
            step: 'probe',
            detail: 'boundary HTTP $code read=0',
          ));
        }
        return ok;
      }
      final sub = streamed.stream.listen((_) {});
      unawaited(sub.cancel());
      logD('health', 'probe(${clientId ?? "unknown"}): HTTP $code (ok)');
      return true;
    } on TimeoutException {
      logD('health', 'probe(${clientId ?? "unknown"}): timeout');
      unawaited(ErrorLogService.instance.recordPlaybackFailure(
        route: clientId,
        step: 'timeout',
        detail: 'probe timeout',
      ));
      return false;
    } catch (e) {
      logD('health', 'probe(${clientId ?? "unknown"}): ${e.runtimeType}');
      unawaited(ErrorLogService.instance.recordPlaybackFailure(
        route: clientId,
        step: ErrorLogService.classifyStep(e),
        detail: 'probe failed',
      ));
      return false;
    } finally {
      if (ownsClient) {
        httpClient.close();
      }
    }
  }
}
