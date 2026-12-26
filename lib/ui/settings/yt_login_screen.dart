// ui/settings/yt_login_screen.dart
//
// In-app WebView for signing in to YouTube Music. The user enters their own
// Google credentials; once redirected to music.youtube.com, only the YouTube
// session cookies are extracted and stored via YtAuthService.

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../../services/yt_auth_service.dart';
import '../../util/log.dart';

class YtLoginScreen extends StatefulWidget {
  const YtLoginScreen({super.key});

  @override
  State<YtLoginScreen> createState() => _YtLoginScreenState();
}

class _YtLoginScreenState extends State<YtLoginScreen> {
  static const _loginUrl =
      'https://accounts.google.com/ServiceLogin?continue=https://music.youtube.com';

  static final RegExp _googleCountryRe =
      RegExp(r'^([a-z0-9-]+\.)*google(\.[a-z]{2,3}){1,2}$');

  late final WebViewController _controller;
  bool _loading = true;
  bool _completed = false;
  final Set<String> _visitedHosts = <String>{};

  static bool _isAllowedHost(String host) {
    final h = host.toLowerCase();
    if (h == 'youtube.com' || h.endsWith('.youtube.com')) return true;
    if (h == 'gstatic.com' || h.endsWith('.gstatic.com')) return true;
    if (_googleCountryRe.hasMatch(h)) return true;
    return false;
  }

  static bool _isAllowedNavigation(String rawUrl) {
    if (rawUrl == 'about:blank') return true;
    final uri = Uri.tryParse(rawUrl);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return false;
    return _isAllowedHost(uri.host);
  }

  void _recordHost(String rawUrl) {
    if (!kDebugMode) return;
    final uri = Uri.tryParse(rawUrl);
    final host = uri?.host.toLowerCase();
    if (host != null && host.isNotEmpty && _visitedHosts.add(host)) {
      logD('yt_login', 'visited host: $host');
    }
  }

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (req) {
            final url = req.url;
            if (url.startsWith('intent://')) {
              final fallback = _extractIntentFallback(url);
              if (fallback != null && _isAllowedNavigation(fallback)) {
                final uri = Uri.tryParse(fallback);
                if (uri != null) {
                  _recordHost(fallback);
                  _controller.loadRequest(uri);
                }
              }
              return NavigationDecision.prevent;
            }
            if (!_isAllowedNavigation(url)) {
              return NavigationDecision.prevent;
            }
            _recordHost(url);
            return NavigationDecision.navigate;
          },
          onPageStarted: (url) {
            _recordHost(url);
            if (mounted) setState(() => _loading = true);
          },
          onPageFinished: (url) async {
            _recordHost(url);
            if (mounted) setState(() => _loading = false);
            await _tryCaptureSession(url);
          },
          onUrlChange: (change) async {
            final url = change.url;
            if (url != null) {
              _recordHost(url);
              await _tryCaptureSession(url);
            }
          },
        ),
      );

    final platform = _controller.platform;
    if (platform is AndroidWebViewController) {
      platform.setAllowFileAccess(false);
      platform.setMixedContentMode(MixedContentMode.neverAllow);
    }

    _controller.loadRequest(Uri.parse(_loginUrl));
  }

  String? _extractIntentFallback(String intentUrl) {
    const marker = 'S.browser_fallback_url=';
    final start = intentUrl.indexOf(marker);
    if (start == -1) return null;
    final rest = intentUrl.substring(start + marker.length);
    final end = rest.indexOf(';');
    final raw = end == -1 ? rest : rest.substring(0, end);
    try {
      final decoded = Uri.decodeComponent(raw);
      return _isAllowedNavigation(decoded) ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _tryCaptureSession(String url) async {
    if (_completed) return;
    final uri = Uri.tryParse(url);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.toLowerCase() != 'music.youtube.com') {
      return;
    }

    final rawCookies = await YtAuthService.instance.readWebViewYouTubeCookies();
    if (rawCookies == null || rawCookies.isEmpty) return;

    final saved =
        await YtAuthService.instance.saveSessionFromCookieHeader(rawCookies);
    if (saved && mounted && !_completed) {
      _completed = true;
      Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: cs.surface,
      appBar: AppBar(
        backgroundColor: cs.surface,
        title: const Text('Sign in to YouTube Music'),
        leading: IconButton(
          tooltip: 'Close',
          icon: const Icon(Icons.close_rounded),
          onPressed: () => Navigator.of(context).pop(false),
        ),
      ),
      body: Stack(
        children: [
          WebViewWidget(controller: _controller),
          if (_loading)
            LinearProgressIndicator(
              minHeight: 2,
              color: cs.primary,
              backgroundColor: cs.surfaceContainerHighest,
            ),
        ],
      ),
    );
  }
}
