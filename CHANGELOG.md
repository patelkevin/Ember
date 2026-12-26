# Changelog

## 1.2.1 (Proposed RC)

- **Security:** Added 128-bit `Random.secure()` per-session token with constant-time validation and HTTPS upstream/redirect host validation on the local loopback audio proxy; added `network_security_config.xml` restricting cleartext HTTP to loopback only.
- **Security:** Required valid 64-hex SHA-256, 200 MiB download cap, strict APK filename regex, 256 KiB manifest cap, and manual redirect host validation in the in-app updater.
- **Security:** Enforced exact HTTPS host validation in the playlist importer; restricted WebView sign-in to HTTPS Google/YouTube domains with file access and mixed content disabled; sanitized offline/podcast download IDs, enforced HTTP 200/206 + timeouts + `sink` close in `finally`; added 10 MiB backup cap and schema/type validation; expanded error-log scrubbing to short JSON-quoted secrets.
- **Compatibility & Branding:** Capitalized **Ember** branding and notification channel name (`Ember`, same channel ID), accepted both `"app": "sable"` and `"app": "ember"` backups, and fixed 5 drifted backup pref keys (`qualityPref`, `dataSaver`, `eqEnabled`, `eqBands`, `loudnessNormalization`).
- **Stability:** Added startup `try/catch` with **Retry** and safe confirmed corrupt-box rename (never auto-deletes); moved `MediaStore` query off the UI thread; typed `currentIndex` as `int`, added bounds/null checks, awaited `reorderQueue`, capped consecutive auto-skips at 3; wrapped loading states in `try/catch/finally`; added missing `mounted` checks and disposed playlist-name `TextEditingController`.

## 1.2.0

- **Radio Hub:** Quick-launch **Supermix**, **Discover**, **Replay**, **Liked radio**, and **top-artist mix** cards built from local listening history and library tracks (reachable from Explore).
- **Sound screen (manual 10-band EQ):** Master on/off switch, manual 31 Hz–16 kHz band sliders, and plain **Reset** to 0 dB (no presets; keeps existing saved `eqBands` compatible and Backup export/import working).
- **On this device (local music):** Paged `MediaStore` scanner with `READ_MEDIA_AUDIO` (API 33+) / `READ_EXTERNAL_STORAGE` (API ≤32), explanation screen before prompting, denied/empty states, and **Songs / Albums / Artists** tabs (no upload, no tracking).
- **Home-screen widget (native Kotlin):** `EmberMediaWidget` (`AppWidgetProvider`) with play/pause/prev/next controls and light/dark colors.
- **Quick Settings tile (native Kotlin):** `EmberPlaybackTile` (`TileService`) to toggle playback from the Android shade.
- **Stream & startup reliability:** Restored `1,500 ms` `hedgeDelay`, added cooperative `HedgeCancelToken` to cancel losing hedged requests, persisted anonymous watch-page session (`6h` TTL, zero cookies) and route health (`30m` TTL, network-scoped), added post-first-frame DNS/TLS + proxy warmup, and added hidden default-off `PerfLog`.
- **Home header polish:** Tightened top-right action buttons for cleaner greeting room.

## 1.1.2

- Fixed mobile-data mid-stream HTTP 403 failures after the first 1 MiB:
  - Unified `StreamService`, `AudioProxyServer`, and `AudioStreamCache.preloadPrefix` onto one shared keep-alive `http.Client` so `/player`, Stage D probes, prefix preloading, and Range chunks share the same socket pool and IP family.
  - Added mid-stream HTTP 403 recovery in `AudioProxyServer` to re-resolve through the next route (`explode` / alternate client) and resume seamlessly from the exact `cursor` byte offset.
  - Added network-signature tagging (`networkSig`) to `AudioCacheEntryMeta` so a 1 MiB prefix cached on Wi-Fi is never served on mobile data.
  - Fixed missing `videoId`/`route` context in `AudioProxyServer` error-log entries (`video=- route=-`).
  - Added **Direct streaming (no proxy)** escape hatch toggle under **Settings → Playback**.

## 1.1.1

- Hardened in-app updater targeting `patelkevin/Ember` (`latest.json`) with strict HTTPS GitHub host allowlist, redirect validation, resumable HTTP `Range` downloads (`206`/`200`/`416`), streaming SHA-256 verification, 12-hour startup throttle, and `tools/release.ps1`.
- Sleep timer: 30-second volume fade-out before pausing (guaranteed volume restore on pause/cancel) plus a custom 5–240 minute duration picker.
- Playback speed control (`0.5x`–`2.0x` in steps, pitch preserved, persisted, active badge on Now Playing, reset to `1.0x`).
- Song info ("Stats for nerds") sheet showing codec, bitrate, route, cache hit, network type, and speed (no URLs or tokens).
- Offline banner with quick **Downloads** action, `FriendlyPlaybackError` classifier (`LOGIN_REQUIRED`, offline, temporarily unavailable), and calm reduced-motion shimmer placeholders on Home.
- Local **Listening stats** (Replay) screen with Week / Month / All time totals, top tracks, and top artists (reachable from Home and Settings; local-only).
- Cached **Explore** screen with YouTube Music moods & genres cards (reachable from Home header).
- Single inline current-lyric line on Now Playing when synced lyrics exist, **Share** song sheet (`share_plus`), and **Undo** snackbar on queue swipe-to-remove.
- Expanded Android Auto browse tree with **Recent**, **Liked**, **Downloads**, and **Playlists** (testing guide in `docs/android_auto.md`).

## 1.1.0

- Android-only, local-storage-only cleanup: removed web, desktop, Apple, `vendor/`, and cloud/Supabase/feedback/heartbeat code and unused dependencies.
- New Ribbon Fold S (`Option 01`) adaptive & monochrome launcher icon and seamless `#111318` splash screen (including Android 12+).
- Added local JSON library backup & restore (**Settings → Backup**) with **Choose file** picker, preview summary, duplicate-free merge, and strict schema validation (no cookies or tokens included).
- Added local sanitized error log (**Settings → About → Error log**) with view, share, and clear support.
- Added `PlaybackFailureClassifier` for clearer offline and YouTube-unavailable messages, plus `FileSystemException` guard in `AudioStreamCache`.
- Split large UI screens (`now_playing_screen.dart`, `library_screen.dart`, `home_screen.dart`) into focused `part` files with no visual or behavior changes.
- Fixed analyzer infos, subscription/timer disposal, proxy route bounding, client-disconnect cancellation, and `onReorderItem` semantics.
- Configured release signing (external keystore via gitignored `android/key.properties`), R8 code shrinking, and resource shrinking (`22.06 MB` arm64 release APK).

## 1.0.0

- Initial release of ember.
