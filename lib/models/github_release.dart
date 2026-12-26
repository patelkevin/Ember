// models/github_release.dart
//
// Parsed shape of the GitHub Releases API `.../releases/latest` response.
// Only the fields the updater needs; defensively parsed so a shape change
// doesn't crash the check.

class GitHubReleaseAsset {
  final String name;
  final String downloadUrl;
  final int size; // bytes
  final String? sha256; // optional lowercase hex digest

  const GitHubReleaseAsset({
    required this.name,
    required this.downloadUrl,
    required this.size,
    this.sha256,
  });

  factory GitHubReleaseAsset.fromJson(Map<String, dynamic> j) =>
      GitHubReleaseAsset(
        name: j['name'] as String? ?? '',
        downloadUrl: j['browser_download_url'] as String? ?? '',
        size: (j['size'] as num?)?.toInt() ?? 0,
        sha256: _normalizeDigest(j['digest'] as String? ?? j['sha256'] as String?),
      );

  static String? _normalizeDigest(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim().replaceFirst(RegExp(r'^sha256:', caseSensitive: false), '');
    if (trimmed.isEmpty) return null;
    return trimmed.toLowerCase();
  }
}

class GitHubRelease {
  final String tagName; // e.g. v1.1.1
  final String version; // normalized, e.g. 1.1.1
  final int? versionCode; // e.g. 10101 (from latest.json)
  final int? minVersionCode; // optional minimum supported versionCode
  final String body; // release notes (markdown / plain text)
  final DateTime? publishedAt;
  final List<GitHubReleaseAsset> assets;

  const GitHubRelease({
    required this.tagName,
    required this.version,
    this.versionCode,
    this.minVersionCode,
    required this.body,
    required this.publishedAt,
    required this.assets,
  });

  factory GitHubRelease.fromJson(Map<String, dynamic> j) {
    final tag = j['tag_name'] as String? ?? '';
    final assets = (j['assets'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(GitHubReleaseAsset.fromJson)
        .toList();
    return GitHubRelease(
      tagName: tag,
      version: tag.replaceFirst(RegExp(r'^[vV]'), ''),
      body: (j['body'] as String? ?? '').trim(),
      publishedAt: DateTime.tryParse(j['published_at'] as String? ?? ''),
      assets: assets,
    );
  }

  /// Parses the `latest.json` manifest format published by `tools/release.ps1`:
  /// `versionName`, `versionCode`, `apkUrl`, `sha256`, `size`, `minVersionCode`,
  /// `releaseNotes`, `publishedAt`.
  ///
  /// Throws [FormatException] when required fields are missing or invalid.
  factory GitHubRelease.fromLatestJson(
    Map<String, dynamic> j, {
    bool allowInsecureHttp = false,
  }) {
    final versionName = (j['versionName'] as String? ?? '').trim();
    final versionCode = (j['versionCode'] as num?)?.toInt();
    final apkUrl = (j['apkUrl'] as String? ?? '').trim();
    final sha256 = (j['sha256'] as String? ?? '')
        .trim()
        .replaceFirst(RegExp(r'^sha256:', caseSensitive: false), '')
        .toLowerCase();
    final size = (j['size'] as num?)?.toInt() ?? 0;
    final minVersionCode = (j['minVersionCode'] as num?)?.toInt();
    final notes = (j['releaseNotes'] as String? ?? '').trim();
    final publishedAt = DateTime.tryParse(j['publishedAt'] as String? ?? '');

    if (versionName.isEmpty) {
      throw const FormatException('Missing versionName in latest.json');
    }
    if (versionCode == null || versionCode <= 0) {
      throw const FormatException('Missing or invalid versionCode in latest.json');
    }
    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(sha256)) {
      throw const FormatException(
        'Missing or invalid sha256 in latest.json (must be 64 hex characters)',
      );
    }
    const maxApkBytes = 200 * 1024 * 1024;
    if (size < 0 || size > maxApkBytes) {
      throw const FormatException('Invalid APK size in latest.json');
    }
    final uri = Uri.tryParse(apkUrl);
    const allowedHosts = {
      'github.com',
      'raw.githubusercontent.com',
      'objects.githubusercontent.com',
      'release-assets.githubusercontent.com',
    };
    final validScheme = uri != null &&
        uri.host.isNotEmpty &&
        (uri.scheme == 'https' || (allowInsecureHttp && uri.scheme == 'http'));
    final validHost = uri != null &&
        ((allowInsecureHttp && uri.scheme == 'http') ||
            allowedHosts.contains(uri.host.toLowerCase()));
    if (!validScheme || !validHost) {
      throw const FormatException(
        'Invalid or disallowed apkUrl in latest.json (must be HTTPS on GitHub)',
      );
    }

    final fileNameRe = RegExp(r'^[A-Za-z0-9._-]+\.apk$');
    final rawName = uri.pathSegments.isNotEmpty ? uri.pathSegments.last : '';
    final candidateFallback = 'ember-$versionName.apk';
    final String fileName;
    if (rawName.isNotEmpty &&
        !rawName.contains('..') &&
        fileNameRe.hasMatch(rawName)) {
      fileName = rawName;
    } else if (!candidateFallback.contains('..') &&
        fileNameRe.hasMatch(candidateFallback)) {
      fileName = candidateFallback;
    } else {
      throw const FormatException('Invalid APK file name in latest.json');
    }

    return GitHubRelease(
      tagName: versionName.startsWith('v') || versionName.startsWith('V')
          ? versionName
          : 'v$versionName',
      version: versionName.replaceFirst(RegExp(r'^[vV]'), ''),
      versionCode: versionCode,
      minVersionCode: minVersionCode,
      body: notes,
      publishedAt: publishedAt,
      assets: [
        GitHubReleaseAsset(
          name: fileName,
          downloadUrl: apkUrl,
          size: size,
          sha256: sha256,
        ),
      ],
    );
  }

  /// The first `.apk` asset (name is NOT hardcoded — matched by extension), or
  /// null when the release ships no installable APK (e.g. desktop-only).
  GitHubReleaseAsset? get apkAsset {
    for (final a in assets) {
      if (a.name.toLowerCase().endsWith('.apk') && a.downloadUrl.isNotEmpty) {
        return a;
      }
    }
    return null;
  }
}
