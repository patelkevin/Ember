// services/error_log_service.dart
//
// Local, size-capped error log stored strictly on-device. Never uploads
// anything over the network and aggressively scrubs URLs, cookies, tokens,
// and auth headers before writing.

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'app_paths.dart';

class ErrorLogService {
  ErrorLogService._();
  static final ErrorLogService instance = ErrorLogService._();

  static const int maxBytes = 128 * 1024; // 128 KiB cap
  static const Duration dedupeWindow = Duration(seconds: 10);
  static const String _fileName = 'error_log.txt';

  File? _overrideFile;
  DateTime Function() _clock = DateTime.now;
  final Map<String, DateTime> _recentKeys = <String, DateTime>{};

  @visibleForTesting
  void setFileForTest(File? file) {
    _overrideFile = file;
    _recentKeys.clear();
  }

  @visibleForTesting
  void setClockForTest(DateTime Function()? clock) {
    _clock = clock ?? DateTime.now;
  }

  Future<File> _resolveFile() async {
    if (_overrideFile != null) return _overrideFile!;
    final dir = await appDataDirectory();
    return File('${dir.path}${Platform.pathSeparator}$_fileName');
  }

  /// Classifies an exception into a short, privacy-safe failure step label.
  static String classifyStep(Object error) {
    if (error is TimeoutException) return 'timeout';
    if (error is SocketException) {
      final msg = error.message.toLowerCase();
      if (msg.contains('failed host lookup') ||
          msg.contains('no address associated')) {
        return 'DNS';
      }
      return 'connect';
    }
    final s = error.toString().toLowerCase();
    if (s.contains('failed host lookup')) return 'DNS';
    if (s.contains('timed out') || s.contains('timeout')) return 'timeout';
    if (s.contains('login_required')) return 'LOGIN_REQUIRED';
    if (s.contains('unplayable')) return 'UNPLAYABLE';
    final httpMatch = RegExp(r'\b(4\d\d|5\d\d)\b').firstMatch(s);
    if (httpMatch != null) return 'HTTP ${httpMatch.group(1)}';
    if (s.contains('socketexception') ||
        s.contains('network is unreachable') ||
        s.contains('connection reset') ||
        s.contains('connection refused')) {
      return 'connect';
    }
    return error.runtimeType.toString();
  }

  /// Scrubs URLs, cookies, tokens, and auth values from [input].
  static String sanitize(String input) {
    var out = input;
    // Strip full URLs (http/https)
    out = out.replaceAll(RegExp(r'https?://\S+'), '[url]');
    // Strip Authorization: Bearer <token> before generic key=value pairs.
    out = out.replaceAll(
      RegExp(r'bearer\s+[^\s;,]+', caseSensitive: false),
      'Bearer [redacted]',
    );
    // Strip Cookie / Authorization / SAPISID / token key=value or JSON-quoted pairs
    out = out.replaceAllMapped(
      RegExp(
        r'"?(cookie|authorization|sapisid|__secure-[a-z0-9_-]+|po_token|access_token|refresh_token|id_token|token|password|secret)"?\s*[:=]\s*(?:"[^"]*"|[^\s;,}]+)',
        caseSensitive: false,
      ),
      (m) => '${m.group(1)}=[redacted]',
    );
    // Strip any leftover long query-like token blobs (48+ chars)
    out = out.replaceAll(RegExp(r'[A-Za-z0-9_\-]{48,}'), '[redacted]');
    return out;
  }

  bool _isDuplicate(String key) {
    final now = _clock();
    // Prune expired keys opportunistically so memory stays tiny.
    _recentKeys.removeWhere((_, ts) => now.difference(ts) > dedupeWindow);
    final prev = _recentKeys[key];
    if (prev != null && now.difference(prev) <= dedupeWindow) {
      return true;
    }
    _recentKeys[key] = now;
    return false;
  }

  /// Best-effort local network type label without extra plugins or permissions.
  static Future<String> detectNetworkType() async {
    try {
      final ifaces = await NetworkInterface.list(
        includeLoopback: false,
        type: InternetAddressType.any,
      );
      if (ifaces.isEmpty) return 'none';
      final names = ifaces.map((i) => i.name.toLowerCase()).toList();
      if (names.any((n) => n.startsWith('wlan') || n.startsWith('wifi'))) {
        return 'wifi';
      }
      if (names.any((n) =>
          n.startsWith('rmnet') ||
          n.startsWith('ccmni') ||
          n.startsWith('pdp') ||
          n.startsWith('wwan'))) {
        return 'mobile';
      }
      return names.first;
    } catch (_) {
      return 'unknown';
    }
  }

  /// Writes a structured, sanitized, deduplicated playback failure entry.
  Future<void> recordPlaybackFailure({
    String? videoId,
    String? route,
    required String step,
    String? network,
    int? retryCount,
    String? detail,
  }) async {
    try {
      final safeId = (videoId == null || videoId.isEmpty) ? '-' : videoId;
      final safeRoute = (route == null || route.isEmpty) ? '-' : route;
      final safeStep = sanitize(step);
      final safeDetail =
          (detail == null || detail.trim().isEmpty) ? '' : ' ${sanitize(detail.trim())}';
      final dedupeKey = '$safeId|$safeRoute|$safeStep|$safeDetail';
      if (_isDuplicate(dedupeKey)) return;

      final net = network ?? await detectNetworkType();
      final ts = _clock().toIso8601String();
      final retryPart = retryCount == null ? '' : ' retry=$retryCount';
      final entry =
          '[$ts] [playback] video=$safeId route=$safeRoute step=$safeStep net=$net$retryPart$safeDetail\n';
      await _append(entry);
    } catch (_) {
      // Never throw from the error logger itself (e.g. disk full or isolate).
    }
  }

  Future<void> record({
    required String source,
    required Object error,
    StackTrace? stack,
  }) async {
    try {
      final msg = sanitize(error.toString());
      final dedupeKey = '$source|${error.runtimeType}|$msg';
      if (_isDuplicate(dedupeKey)) return;

      final ts = _clock().toIso8601String();
      final stackLine = stack == null
          ? ''
          : '\n  ${sanitize(stack.toString().split('\n').take(4).join('\n  '))}';
      final entry = '[$ts] [$source] ${error.runtimeType}: $msg$stackLine\n';
      await _append(entry);
    } catch (_) {
      // Never throw from the error logger itself (e.g. disk full).
    }
  }

  Future<void> _append(String entry) async {
    final file = await _resolveFile();
    String existing = '';
    if (await file.exists()) {
      existing = await file.readAsString();
    }
    var combined = existing + entry;
    if (combined.length > maxBytes) {
      // Keep the newest tail within maxBytes, trimmed on a newline boundary.
      var tail = combined.substring(combined.length - maxBytes);
      final nl = tail.indexOf('\n');
      if (nl != -1 && nl + 1 < tail.length) {
        tail = tail.substring(nl + 1);
      }
      combined = tail;
    }
    await file.parent.create(recursive: true);
    await file.writeAsString(combined, flush: false);
  }

  Future<String> readAll() async {
    try {
      final file = await _resolveFile();
      if (!await file.exists()) return '';
      return await file.readAsString();
    } catch (_) {
      return '';
    }
  }

  Future<void> clear() async {
    _recentKeys.clear();
    try {
      final file = await _resolveFile();
      if (await file.exists()) await file.delete();
    } catch (_) {
      // Ignore delete failures.
    }
  }

  Future<File?> getExistingFile() async {
    final file = await _resolveFile();
    return await file.exists() ? file : null;
  }
}
