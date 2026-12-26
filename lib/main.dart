// main.dart
import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'services/app_paths.dart';
import 'controllers/download_controller.dart';
import 'controllers/audio_effects_controller.dart';
import 'controllers/font_controller.dart';
import 'controllers/import_controller.dart';
import 'controllers/lyrics_controller.dart';
import 'controllers/player_controller.dart';
import 'controllers/playlist_download_controller.dart';
import 'controllers/update_controller.dart';
import 'podcast/controllers/podcast_library_controller.dart';
import 'podcast/controllers/podcast_mode_controller.dart';
import 'podcast/controllers/podcast_player_controller.dart';
import 'shared/media_domain.dart';
import 'services/artist_service.dart';
import 'services/audio_handler.dart';
import 'services/battery_optimization.dart';
import 'services/error_log_service.dart';
import 'services/yt_auth_service.dart';
import 'ui/shell/app_shortcuts.dart';
import 'ui/shell/root_shell.dart';
import 'ui/shell/startup_screen.dart';
import 'ui/theme/app_m3_theme.dart';
import 'ui/theme/dynamic_color_controller.dart';

void main() async {
  await runZonedGuarded(() async {
    WidgetsFlutterBinding.ensureInitialized();
    // Capture uncaught Flutter and platform errors into the local sanitized log.
    FlutterError.onError = (details) {
      FlutterError.presentError(details);
      unawaited(ErrorLogService.instance.record(
        source: 'flutter',
        error: details.exception,
        stack: details.stack,
      ));
    };
    PlatformDispatcher.instance.onError = (error, stack) {
      unawaited(ErrorLogService.instance.record(
        source: 'platform',
        error: error,
        stack: stack,
      ));
      return true;
    };
    SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
      statusBarColor: Color(0xFF0C0D11),
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: Color(0xFF0C0D11),
      systemNavigationBarIconBrightness: Brightness.light,
    ));
    runApp(const EmberBootstrapApp());
  }, (error, stack) {
    unawaited(ErrorLogService.instance.record(
      source: 'zone',
      error: error,
      stack: stack,
    ));
  });
}

class EmberBootstrapApp extends StatefulWidget {
  const EmberBootstrapApp({super.key});

  @override
  State<EmberBootstrapApp> createState() => _EmberBootstrapAppState();
}

class _EmberBootstrapAppState extends State<EmberBootstrapApp> {
  double _progress = 0.18;
  bool _ready = false;
  String? _error;
  String? _failedBoxName;
  String? _dataDirPath;

  static const List<String> _boxNames = <String>[
    'AppPrefs',
    'SongsUrlCache',
    'LibraryBox',
    'CacheBox',
    'DownloadsBox',
    'ListeningHistory',
    'PodcastBox',
    'PodcastHistory',
    'PodcastCache',
  ];

  @override
  void initState() {
    super.initState();
    unawaited(_bootstrap());
  }

  Future<void> _bootstrap() async {
    if (mounted) {
      setState(() {
        _error = null;
        _failedBoxName = null;
        _progress = 0.18;
      });
    }
    final startedAt = DateTime.now();

    try {
      // ── Hive init ────────────────────────────────────────────────────────
      final dir = await appDataDirectory();
      _dataDirPath = dir.path;
      Hive.init(dir.path);
      if (mounted) setState(() => _progress = 0.35);

      // Open boxes individually so a corrupted box can be identified precisely
      // without ever auto-deleting user data.
      for (final name in _boxNames) {
        if (Hive.isBoxOpen(name)) continue;
        try {
          await Hive.openBox(name);
        } catch (e) {
          _failedBoxName = name;
          throw Exception('Could not open "$name" storage box.');
        }
      }
      await YtAuthService.instance.init();
      if (mounted) setState(() => _progress = 0.65);

      // ── Register audio handler & controllers ─────────────────────────────
      final audioHandler = await initAudioService();
      _registerControllers(audioHandler);
      if (mounted) setState(() => _progress = 1.0);

      // Brief minimum dwell so the startup screen transitions gracefully.
      final elapsed = DateTime.now().difference(startedAt);
      const minDwell = Duration(milliseconds: 550);
      if (elapsed < minDwell) {
        await Future<void>.delayed(minDwell - elapsed);
      }

      if (!mounted) return;
      setState(() => _ready = true);

      WidgetsBinding.instance.addPostFrameCallback((_) {
        BatteryOptimization.maybePrompt();
        Get.find<UpdateController>().checkOnStartup();
        if (audioHandler is MyAudioHandler) {
          unawaited(audioHandler.warmUpAfterFirstFrame());
        }
      });
    } catch (e, st) {
      unawaited(ErrorLogService.instance.record(
        source: 'bootstrap',
        error: e,
        stack: st,
      ));
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _renameCorruptBoxAndRetry(String boxName) async {
    final dirPath = _dataDirPath;
    if (dirPath == null) return;
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final lower = boxName.toLowerCase();
    for (final ext in const ['.hive', '.lock']) {
      final f = File('$dirPath/$lower$ext');
      if (await f.exists()) {
        await f.rename('$dirPath/$lower$ext.corrupt-$stamp');
      }
    }
    await _bootstrap();
  }

  @override
  Widget build(BuildContext context) {
    if (_ready) {
      return const YTPlayerApp();
    }
    return MaterialApp(
      title: 'Ember',
      debugShowCheckedModeBanner: false,
      theme: AppM3Theme.dark(AppFont.googleSans),
      home: EmberStartupScreen(
        progress: _progress,
        errorMessage: _error,
        failedBoxName: _failedBoxName,
        onRetry: _bootstrap,
        onResetCorruptBox: _failedBoxName == null
            ? null
            : () => _renameCorruptBoxAndRetry(_failedBoxName!),
      ),
    );
  }
}

void _registerControllers(dynamic audioHandler) {

  // ── Register PlayerController as GetX dependency ──────────────────────────
  Get.put(PlayerController(audioHandler: audioHandler));
  final lyricsController = Get.put(LyricsController());

  // Equalizer + mono state and persistence. Registered after the audio handler
  // so the first apply has a player to talk to where one already exists.
  final audioEffectsController = Get.put(AudioEffectsController());

  // Drives the artwork → accent/base color theming used across the UI.
  Get.put(DynamicColorController());

  // Persists the selected app typeface (defaults to System Default / Roboto).
  Get.put(FontController());

  // Offline downloads (file persistence + reactive progress/list).
  Get.put(DownloadController());

  // Background playlist import (non-blocking; renders placeholder tiles in
  // the Library while imports resolve).
  Get.put(ImportController());

  // Background playlist offline downloads (separate from the per-track
  // Downloads tab; drives the tile download badges).
  Get.put(PlaylistDownloadController());

  // In-app updater (GitHub Releases). Registered here so Settings can find it;
  // the actual startup check runs post-first-frame below.
  Get.put(UpdateController());

  // ── Podcast Mode ──────────────────────────────────────────────────────────
  // Registered eagerly (not lazily) for two reasons: RootShell reads the mode
  // on its FIRST frame, and PodcastPlayerController must be subscribed to the
  // audio handler before any episode can start — including one restored from
  // a previous session. All three are cheap: they read a few Hive keys and
  // attach stream listeners. Nothing music-side is aware of them.
  Get.put(PodcastModeController());
  Get.put(PodcastPlayerController(audioHandler: audioHandler));
  Get.put(PodcastLibraryController());

// Listen to song changes and auto-fetch lyrics
ever(Get.find<PlayerController>().currentSong, (song) {
  // Skipped for podcast episodes: lyrics are a music feature, and looking one
  // up for an episode is a guaranteed-miss network call that would also leave
  // podcast metadata sitting in the music lyrics controller.
  if (song != null && !isPodcastItem(song)) {
    final pc = Get.find<PlayerController>();
    final dur = song.duration ??
        (pc.progressBarState.value.total > Duration.zero
            ? pc.progressBarState.value.total
            : null);
    lyricsController.fetchLyrics(
      trackId:      song.id,
      title:        song.title,
      artist:       song.artist ?? '',
      thumbnailUrl: song.artUri?.toString(),
      duration:     dur,
    );
    // Warm the artist profile in the background while the song plays so
    // tapping the artist name opens instantaneously.
    final primaryArtist = (song.artist ?? '').split(',').first.trim();
    if (primaryArtist.isNotEmpty) {
      ArtistService.prefetch(primaryArtist);
    }
  }
});

// Both backends keep their equalizer settings across tracks, but neither's
// underlying platform player exists yet at the points where we'd like to
// apply them, so the settings have nowhere to land. On desktop,
// PlaybackEngine.init() never calls setAudioSource, so just_audio's native
// platform (and MediaKitPlayer with it) is only created by the FIRST
// loadCurrent() — and audio_handler.dart's mediaItem.add(song) (which drives
// the hook below) runs BEFORE that loadCurrent() call on both the normal
// play path and restoreSession. So on cold start this hook alone finds no
// player and reapply() is a no-op for track 1. The player can also be torn
// down and recreated mid-session (e.g. AudioPlayer.stop() during
// playback-error recovery), silently dropping the chain again. Android has
// the same shape of problem for a different reason: just_audio can't report
// the device equalizer's bands until the effect activates with the platform
// player, so a pre-playback apply times out and defers. The second worker
// below (on buttonState reaching `playing`) re-asserts once playback has
// actually started, i.e. once the player is guaranteed to exist — between
// the two hooks the settings always land. Reapplying is idempotent and
// cheap, so firing on every track change AND every play is fine.
ever(Get.find<PlayerController>().currentSong,
    (_) => audioEffectsController.reapply());
ever(Get.find<PlayerController>().buttonState, (state) {
  if (state == PlayButtonState.playing) audioEffectsController.reapply();
});
}

class YTPlayerApp extends StatelessWidget {
  const YTPlayerApp({super.key});

  @override
  Widget build(BuildContext context) {
    final fc = Get.find<FontController>();
    return Obx(() {
      final font = fc.font.value;
      return GetMaterialApp(
        title: 'Ember',
        debugShowCheckedModeBanner: false,
        theme: AppM3Theme.light(font),
        darkTheme: AppM3Theme.dark(font),
        themeMode: ThemeMode.dark,
        // Mounts the global keyboard shortcuts ABOVE the root Navigator, so they
        // resolve on every route — including pushed full-screen ones (Now
        // Playing, Album/Mix detail). Previously they lived inside DesktopShell,
        // below the Navigator, and never fired on a pushed route.
        builder: (context, child) =>
            AppShortcuts(child: child ?? const SizedBox.shrink()),
        home: const RootShell(),
      );
    });
  }
}