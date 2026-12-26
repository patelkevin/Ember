// controllers/update_controller.dart
//
// GetX orchestration for the in-app updater. Single entry point for both the
// silent startup check and the manual "Check for updates" in Settings. Holds
// the reactive download state the update dialog binds to. Reuses UpdateService
// (GitHub), ApkDownloadService (streamed download), AppInstaller (native), and
// Hive AppPrefs (ignored version). No UI here — the dialog is shown via
// Get.dialog by callers / checkOnStartup.

import 'dart:async';

import 'package:get/get.dart';
import 'package:hive/hive.dart';

import '../models/github_release.dart';
import '../services/apk_download_service.dart';
import '../services/app_installer.dart';
import '../services/update_service.dart';
import '../ui/update/update_dialog.dart';

enum UpdatePhase { idle, downloading, needsPermission, error, done }

class UpdateController extends GetxController {
  static UpdateController get to => Get.find();

  /// The newer release found by the last check (null = none / up to date).
  final available = Rxn<GitHubRelease>();
  final currentVersion = ''.obs;
  int _currentVersionCode = 0;

  /// Download / install lifecycle for the dialog to bind to.
  final phase = UpdatePhase.idle.obs;
  final progress = 0.0.obs; // 0..1
  final errorMessage = RxnString();

  bool _promptedThisLaunch = false;
  bool _cancelRequested = false;

  static const _ignoredKey = 'ignoredUpdateVersion';
  static const _ignoredCodeKey = 'ignoredUpdateVersionCode';
  static const _lastCheckMsKey = 'lastUpdateCheckMs';
  static const checkInterval = Duration(hours: 12);

  Box get _prefs => Hive.box('AppPrefs');

  /// True when an automatic startup check is allowed given [lastCheckMs].
  static bool shouldAutoCheck(int? lastCheckMs, {DateTime? now}) {
    if (lastCheckMs == null || lastCheckMs <= 0) return true;
    final currentMs = (now ?? DateTime.now()).millisecondsSinceEpoch;
    return currentMs - lastCheckMs >= checkInterval.inMilliseconds;
  }

  // ── Checks ─────────────────────────────────────────────────────────────────

  /// Silent, non-blocking startup check. Cleans up stale downloaded APKs from
  /// prior launches, checks at most once every 12 hours, and shows the dialog
  /// at most once per launch for a newer, non-ignored version on Android.
  Future<void> checkOnStartup() async {
    if (_promptedThisLaunch || !GetPlatform.isAndroid) return;
    // Remove finished APKs left behind from earlier installs.
    unawaited(ApkDownloadService.clearCachedUpdates());

    final lastCheckMs = _prefs.get(_lastCheckMsKey) as int?;
    if (!shouldAutoCheck(lastCheckMs)) return;

    try {
      await _prefs.put(_lastCheckMsKey, DateTime.now().millisecondsSinceEpoch);
      final rel = await _fetchIfNewer();
      if (rel == null) return;
      final ignored = _prefs.get(_ignoredKey) as String?;
      final ignoredCode = _prefs.get(_ignoredCodeKey) as int?;
      if (UpdateService.isVersionIgnored(
        rel,
        ignoredVersion: ignored,
        ignoredVersionCode: ignoredCode,
      )) {
        return; // user asked to skip this (or an older) version
      }
      _promptedThisLaunch = true;
      showUpdateDialog(rel);
    } catch (_) {
      // Startup check is best-effort — never surface an error here.
    }
  }

  /// Manual check (Settings). Always bypasses the 12-hour throttle. Returns
  /// the newer release, or null when already up to date. Throws
  /// [UpdateException] (friendly message) on failure so the caller can show it.
  Future<GitHubRelease?> checkManual() async {
    errorMessage.value = null;
    await _prefs.put(_lastCheckMsKey, DateTime.now().millisecondsSinceEpoch);
    final rel = await _fetchIfNewer();
    return rel;
  }

  /// Fetch latest + compare with the installed version. Returns the release
  /// only when it's strictly newer AND ships an installable APK.
  Future<GitHubRelease?> _fetchIfNewer() async {
    final build = await UpdateService.currentBuild();
    currentVersion.value = build.version;
    _currentVersionCode = build.versionCode;
    final rel = await UpdateService.fetchLatest();
    if (rel == null || rel.apkAsset == null) {
      available.value = null;
      return null;
    }
    final newer = UpdateService.isUpdateNewer(
      rel,
      currentVersion: _currentVersionCode > 0 ? build.version : currentVersion.value,
      currentVersionCode: _currentVersionCode,
    );
    available.value = newer ? rel : null;
    return available.value;
  }

  // ── Download + install ──────────────────────────────────────────────────────

  /// Download the release APK (reporting [progress]) and launch the installer.
  /// Drives [phase]/[errorMessage] for the dialog. Never throws.
  Future<void> downloadAndInstall(GitHubRelease rel) async {
    final asset = rel.apkAsset;
    if (asset == null) {
      phase.value = UpdatePhase.error;
      errorMessage.value = 'This release has no APK to install.';
      return;
    }

    _cancelRequested = false;
    errorMessage.value = null;
    progress.value = 0;
    phase.value = UpdatePhase.downloading;

    String path;
    try {
      path = await ApkDownloadService.download(
        asset.downloadUrl,
        fileName: asset.name,
        expectedSha256: asset.sha256,
        expectedSize: asset.size > 0 ? asset.size : null,
        onProgress: (p) => progress.value = p,
        isCancelled: () => _cancelRequested,
      );
    } on ApkDownloadCancelled {
      phase.value = UpdatePhase.idle;
      return;
    } on UpdateException catch (e) {
      phase.value = UpdatePhase.error;
      errorMessage.value = e.message;
      return;
    } catch (_) {
      phase.value = UpdatePhase.error;
      errorMessage.value = 'Download failed. Please try again.';
      return;
    }

    // Android 8+ needs the one-time "install unknown apps" grant.
    if (!await AppInstaller.canInstall()) {
      phase.value = UpdatePhase.needsPermission;
      errorMessage.value =
          'Allow ember to install apps, then tap Update again.';
      _pendingApkPath = path;
      return;
    }

    await _launchInstaller(path);
  }

  String? _pendingApkPath;

  /// After the user returns from the permission screen, retry the install
  /// without re-downloading if we already have the APK.
  Future<void> retryInstall() async {
    final path = _pendingApkPath;
    if (path == null) return;
    if (!await AppInstaller.canInstall()) {
      errorMessage.value =
          'Still not allowed — enable "install unknown apps" for ember.';
      return;
    }
    await _launchInstaller(path);
  }

  Future<void> _launchInstaller(String path) async {
    try {
      await AppInstaller.installApk(path);
      phase.value = UpdatePhase.done; // system installer takes over
    } catch (_) {
      phase.value = UpdatePhase.error;
      errorMessage.value = 'Could not start the installer.';
    }
  }

  Future<void> openPermissionSettings() =>
      AppInstaller.openInstallPermissionSettings();

  void cancelDownload() => _cancelRequested = true;

  /// "Skip this version" — don't prompt again for this (or older) version.
  void ignoreVersion() {
    final rel = available.value;
    if (rel == null) return;
    _prefs.put(_ignoredKey, rel.version);
    if (rel.versionCode != null) {
      _prefs.put(_ignoredCodeKey, rel.versionCode);
    }
  }

  /// Reset the transient download state when the dialog closes.
  void resetPhase() {
    phase.value = UpdatePhase.idle;
    progress.value = 0;
    errorMessage.value = null;
    _cancelRequested = false;
  }
}
