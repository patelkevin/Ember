// services/update_service.dart
//
// Fetches the latest release manifest (`latest.json`) over HTTPS and reports
// the installed version/versionCode. Pure service — no UI, no state. All
// failures surface as [UpdateException] with a friendly, user-showable message.
// Sends no analytics and no device identifiers.

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';

import '../models/github_release.dart';
import 'version_comparator.dart';

/// A user-facing update error. `.message` is safe to show in a snackbar/dialog.
class UpdateException implements Exception {
  final String message;
  const UpdateException(this.message);
  @override
  String toString() => message;
}

class InstalledVersion {
  final String version;
  final int versionCode;
  const InstalledVersion({required this.version, required this.versionCode});
}

class UpdateService {
  static const _enabled = true;
  static const owner = 'patelkevin';
  static const repo = 'Ember';

  /// Only these HTTPS hosts are accepted for manifests, APK URLs, and redirects.
  static const allowedHosts = <String>{
    'github.com',
    'raw.githubusercontent.com',
    'objects.githubusercontent.com',
    'release-assets.githubusercontent.com',
  };

  /// Public manifest published by `tools/release.ps1`.
  static const manifestUrl =
      'https://raw.githubusercontent.com/$owner/$repo/main/latest.json';

  /// Public releases page (fallback link).
  static const releasesPageUrl =
      'https://github.com/$owner/$repo/releases/latest';

  /// True when [uri] uses HTTPS and points to one of [allowedHosts].
  static bool isAllowedUrl(Uri? uri, {bool allowInsecureHttp = false}) {
    if (uri == null || uri.host.isEmpty) return false;
    if (allowInsecureHttp && uri.scheme == 'http') return true;
    if (uri.scheme != 'https') return false;
    return allowedHosts.contains(uri.host.toLowerCase());
  }

  /// Fetch the latest published release manifest. Returns null when updates are
  /// disabled. Throws [UpdateException] on network / HTTP / rate-limit / parse
  /// failure.
  static Future<GitHubRelease?> fetchLatest({
    http.Client? client,
    Uri? overrideManifestUrl,
    bool allowInsecureHttp = false,
  }) async {
    if (!_enabled && overrideManifestUrl == null) return null;
    final uri = overrideManifestUrl ?? Uri.parse(manifestUrl);
    if (!isAllowedUrl(uri, allowInsecureHttp: allowInsecureHttp)) {
      throw const UpdateException(
        'Update manifest URL must use HTTPS on GitHub.',
      );
    }

    const maxManifestBytes = 256 * 1024;
    final ownedClient = client == null;
    final httpClient = client ?? http.Client();
    http.StreamedResponse? streamed;
    var currentUri = uri;
    var bodyBytes = <int>[];
    try {
      for (var hops = 0; hops < 5; hops++) {
        final req = http.Request('GET', currentUri)
          ..followRedirects = false
          ..headers['Accept'] = 'application/json';
        streamed =
            await httpClient.send(req).timeout(const Duration(seconds: 15));
        final code = streamed.statusCode;
        if (code == 301 ||
            code == 302 ||
            code == 303 ||
            code == 307 ||
            code == 308) {
          final loc = streamed.headers['location'];
          if (loc == null || loc.isEmpty) {
            throw const UpdateException(
                'Update manifest redirect missing target URL.');
          }
          final nextUri = currentUri.resolve(loc);
          if (!isAllowedUrl(nextUri, allowInsecureHttp: allowInsecureHttp)) {
            throw const UpdateException(
              'Update manifest redirected to a disallowed host.',
            );
          }
          await streamed.stream.drain<void>();
          currentUri = nextUri;
          continue;
        }
        break;
      }

      if (streamed == null) {
        throw const UpdateException('No response from update server.');
      }
      final status = streamed.statusCode;
      if (status == 301 ||
          status == 302 ||
          status == 303 ||
          status == 307 ||
          status == 308) {
        throw const UpdateException('Too many redirects checking for updates.');
      }

      switch (status) {
        case 200:
          break;
        case 403:
        case 429:
          throw const UpdateException(
              'Update server is rate-limiting checks — try again later.');
        case 404:
          throw const UpdateException('No releases found yet.');
        default:
          throw UpdateException('Update check failed (HTTP $status).');
      }

      await for (final chunk
          in streamed.stream.timeout(const Duration(seconds: 15))) {
        if (bodyBytes.length + chunk.length > maxManifestBytes) {
          throw const UpdateException('Update manifest is unexpectedly large.');
        }
        bodyBytes.addAll(chunk);
      }
    } on UpdateException {
      rethrow;
    } on TimeoutException {
      throw const UpdateException('The update check timed out — try again later.');
    } catch (_) {
      throw const UpdateException('No internet connection.');
    } finally {
      if (ownedClient) httpClient.close();
    }

    try {
      final raw = utf8.decode(bodyBytes);
      final body = raw.startsWith('\uFEFF') ? raw.substring(1) : raw;
      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Manifest root is not a JSON object');
      }
      return GitHubRelease.fromLatestJson(
        decoded,
        allowInsecureHttp: allowInsecureHttp,
      );
    } catch (_) {
      throw const UpdateException('Could not read the release information.');
    }
  }

  /// True when [candidate] is strictly newer than the installed build.
  /// Compares `versionCode` when available; otherwise falls back to semver.
  static bool isUpdateNewer(
    GitHubRelease candidate, {
    required String currentVersion,
    required int currentVersionCode,
  }) {
    final code = candidate.versionCode;
    if (code != null && currentVersionCode > 0) {
      return code > currentVersionCode;
    }
    return VersionComparator.isNewer(candidate.version, currentVersion);
  }

  /// True when the user has already skipped [candidate] (or a newer one).
  static bool isVersionIgnored(
    GitHubRelease candidate, {
    String? ignoredVersion,
    int? ignoredVersionCode,
  }) {
    final code = candidate.versionCode;
    if (code != null && ignoredVersionCode != null && ignoredVersionCode > 0) {
      return code <= ignoredVersionCode;
    }
    if (ignoredVersion != null && ignoredVersion.isNotEmpty) {
      return VersionComparator.compare(candidate.version, ignoredVersion) <= 0;
    }
    return false;
  }

  /// The installed app version (e.g. `1.1.0`) and build number (`10100`).
  static Future<InstalledVersion> currentBuild() async {
    final info = await PackageInfo.fromPlatform();
    return InstalledVersion(
      version: info.version,
      versionCode: int.tryParse(info.buildNumber) ?? 0,
    );
  }

  /// The installed app version (e.g. `1.1.0`), from the platform package info.
  static Future<String> currentVersion() async =>
      (await currentBuild()).version;
}
