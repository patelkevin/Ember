# Ember

Ember is an Android-only (`arm64-v8a`), local-first YouTube audio player built with Flutter and Material 3 Expressive.

All library data, playlists, listening history, and offline downloads stay on your device using Hive. Optional YouTube Music sign-in uses an in-app WebView and stores session credentials securely on-device (`flutter_secure_storage`). There is no cloud sync, telemetry, or backend server.

## Platform

- **Android only** (`arm64-v8a` / 64-bit Android devices).
- iOS, macOS, Linux, Windows, and web targets are not supported.

## How to Install

1. Download the latest `ember-<version>-arm64-v8a.apk` from the [Releases](https://github.com/patelkevin/Ember/releases) page.
2. Open the downloaded APK on your Android phone.
3. When prompted, allow your browser or file manager the **Install unknown apps** permission.
4. Tap **Install**. Future updates can be checked from **Settings → About → Check for updates** and are verified by SHA-256 checksum and file size before installing.

## Requirements (Building from Source)

- Flutter SDK (Dart `>=3.1.5 <4.0.0`)
- Android SDK & JDK 17+ configured for Flutter Android builds

## How to Build

```bash
flutter pub get
flutter analyze --no-fatal-infos
flutter test
flutter build apk --debug
```

To install a debug build on a connected device without clearing app data:

```bash
adb install -r build/app/outputs/flutter-apk/app-debug.apk
```

### Release Builds

A release signing key is **not** included in this repository. To produce your own signed release APK, create an external keystore outside the repository and add a gitignored `android/key.properties` file:

```properties
storePassword=<your-store-password>
keyPassword=<your-key-password>
keyAlias=<your-key-alias>
storeFile=/absolute/path/to/your-release.jks
```

If `android/key.properties` is absent, release builds fall back to debug signing so fresh clones still compile.

```bash
flutter build apk --release --split-per-abi --target-platform android-arm64
```

## Diagnostics & Android Auto

- **Local error log:** Uncaught Flutter, platform, zone, and playback errors are scrubbed (no URLs, cookies, or tokens) and saved to a 128 KiB capped file on-device under **Settings → About → Error log**.
- **Android Auto:** Browse tree includes **Recent**, **Liked**, **Downloads**, and **Playlists**. See [docs/android_auto.md](docs/android_auto.md) for Desktop Head Unit testing steps.

## Copyright

Copyright 2026 Kevin Patel. All rights reserved.

This source code is made publicly visible for transparency and reference only. It is **not** open source and is not licensed for reuse, modification, or redistribution without explicit written permission from the copyright holder.
