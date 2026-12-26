// services/yt_auth_service.dart
//
// Manages YouTube Music session cookies stored securely on-device via
// flutter_secure_storage. Never captures passwords, never logs cookies, and
// only exposes auth headers for HTTPS requests to music.youtube.com.

import 'dart:convert';
import 'dart:io' show Platform;

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:get/get.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'home_feed_cache.dart';

class YtAuthService {
  YtAuthService._();
  static final YtAuthService instance = YtAuthService._();

  static const _storage = FlutterSecureStorage();
  static const _cookieChannel = MethodChannel('com.ember/yt_cookies');

  static const _kCookieKey = 'yt_music_cookie_header';
  static const _kSapisidKey = 'yt_music_sapisid';
  static const _origin = 'https://music.youtube.com';

  final RxBool isSignedIn = false.obs;

  String? _cookieHeader;
  String? _sapisid;

  /// Non-sensitive identifier for the current session state (`'signed_out'` or
  /// a SHA-256 hash of SAPISID) used only for scoping local caches.
  String get accountFingerprint {
    final sapisid = _sapisid;
    if (!isSignedIn.value || sapisid == null || sapisid.isEmpty) {
      return 'signed_out';
    }
    return sha256.convert(utf8.encode(sapisid)).toString();
  }

  /// Loads any saved YouTube Music session from secure storage.
  Future<void> init() async {
    try {
      final cookie = await _storage.read(key: _kCookieKey);
      final sapisid = await _storage.read(key: _kSapisidKey);
      if (cookie != null &&
          cookie.isNotEmpty &&
          sapisid != null &&
          sapisid.isNotEmpty) {
        _cookieHeader = cookie;
        _sapisid = sapisid;
        isSignedIn.value = true;
      } else {
        _cookieHeader = null;
        _sapisid = null;
        isSignedIn.value = false;
      }
    } catch (_) {
      _cookieHeader = null;
      _sapisid = null;
      isSignedIn.value = false;
    }
  }

  /// Reads cookies for `https://music.youtube.com` from the platform WebView
  /// cookie store. Returns null if unavailable.
  Future<String?> readWebViewYouTubeCookies() async {
    if (!Platform.isAndroid) return null;
    try {
      return await _cookieChannel.invokeMethod<String>(
        'getCookies',
        const {'url': _origin},
      );
    } catch (_) {
      return null;
    }
  }

  /// Parses and stores only the YouTube session cookies when SAPISID /
  /// __Secure-3PAPISID is present. Returns true if a valid session was saved.
  Future<bool> saveSessionFromCookieHeader(String rawCookieHeader) async {
    final parsed = _parseCookies(rawCookieHeader);
    final sapisid = parsed['SAPISID'] ?? parsed['__Secure-3PAPISID'];
    if (sapisid == null || sapisid.isEmpty) return false;

    // Keep only YouTube/Google session cookies needed for authenticated
    // InnerTube requests.
    const allowedNames = <String>{
      'SAPISID',
      '__Secure-3PAPISID',
      '__Secure-1PAPISID',
      'APISID',
      'SID',
      'HSID',
      'SSID',
      '__Secure-1PSID',
      '__Secure-3PSID',
      '__Secure-1PSIDTS',
      '__Secure-3PSIDTS',
      'SIDCC',
      '__Secure-1PSIDCC',
      '__Secure-3PSIDCC',
      'LOGIN_INFO',
      'PREF',
      'VISITOR_INFO1_LIVE',
      'YSC',
    };

    final filtered = <String>[];
    for (final entry in parsed.entries) {
      if (allowedNames.contains(entry.key) && entry.value.isNotEmpty) {
        filtered.add('${entry.key}=${entry.value}');
      }
    }
    if (filtered.isEmpty) return false;

    final prevFingerprint = accountFingerprint;
    final header = filtered.join('; ');
    await _storage.write(key: _kCookieKey, value: header);
    await _storage.write(key: _kSapisidKey, value: sapisid);
    _cookieHeader = header;
    _sapisid = sapisid;
    isSignedIn.value = true;
    if (accountFingerprint != prevFingerprint) {
      await HomeFeedCache.clear();
    }
    return true;
  }

  /// Returns authenticated InnerTube headers for HTTPS requests to
  /// `https://music.youtube.com`, or null when signed out.
  Map<String, String>? authHeadersFor(Uri uri) {
    if (uri.scheme != 'https' || uri.host != 'music.youtube.com') return null;
    final cookie = _cookieHeader;
    final sapisid = _sapisid;
    if (!isSignedIn.value ||
        cookie == null ||
        cookie.isEmpty ||
        sapisid == null ||
        sapisid.isEmpty) {
      return null;
    }
    final ts = (DateTime.now().millisecondsSinceEpoch ~/ 1000).toString();
    final digest = sha1.convert(utf8.encode('$ts $sapisid $_origin')).toString();
    return {
      'Cookie': cookie,
      'Authorization': 'SAPISIDHASH ${ts}_$digest',
      'X-Origin': _origin,
      'Origin': _origin,
    };
  }

  /// Returns true only when the response clearly indicates the session is no
  /// longer valid (401 or explicit UNAUTHENTICATED / LOGIN_REQUIRED error),
  /// avoiding false sign-outs on a single generic 403.
  bool isSessionInvalidResponse(int statusCode, String body) {
    if (statusCode == 401) return true;
    if (statusCode != 403 && statusCode != 400) return false;
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map) {
        final err = decoded['error'];
        if (err is Map) {
          final status = (err['status'] as String? ?? '').toUpperCase();
          final msg = (err['message'] as String? ?? '').toUpperCase();
          if (status == 'UNAUTHENTICATED' ||
              msg.contains('LOGIN_REQUIRED') ||
              msg.contains('INVALID CREDENTIALS')) {
            return true;
          }
        }
      }
    } catch (_) {}
    return false;
  }

  /// Deletes stored session cookies and clears WebView cookies.
  Future<void> signOut() async {
    _cookieHeader = null;
    _sapisid = null;
    isSignedIn.value = false;
    await HomeFeedCache.clear();
    try {
      await _storage.delete(key: _kCookieKey);
      await _storage.delete(key: _kSapisidKey);
    } catch (_) {}
    try {
      await WebViewCookieManager().clearCookies();
    } catch (_) {}
    if (Platform.isAndroid) {
      try {
        await _cookieChannel.invokeMethod<void>('clearCookies');
      } catch (_) {}
    }
  }

  Map<String, String> _parseCookies(String raw) {
    final out = <String, String>{};
    for (final part in raw.split(';')) {
      final idx = part.indexOf('=');
      if (idx <= 0) continue;
      final k = part.substring(0, idx).trim();
      final v = part.substring(idx + 1).trim();
      if (k.isNotEmpty) out[k] = v;
    }
    return out;
  }
}
