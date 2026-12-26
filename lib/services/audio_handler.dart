// audio_handler.dart
// MyAudioHandler is the audio_service-facing layer:
//   - BaseAudioHandler + GetxServiceMixin (notification / lockscreen contract)
//   - queue / mediaItem / playbackState BehaviorSubjects
//   - customAction command bus (UI talks to playback only through here)
//   - URL resolution via checkNGetUrl() + isolate-backed YouTube fetching
//
// The actual player (AudioPlayer + ConcatenatingAudioSource), the
// PlaybackPhase state machine, the audio-source factory, loudness
// normalization, and the auto-advance trigger live in PlaybackEngine.
// The queue's permutation/shuffle/loop logic lives in QueueManager.
// Predictive recommendation refill lives in AutoplayOrchestrator
// (wired from PlayerController).

import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:get/get.dart';
import 'package:hive/hive.dart';
import 'package:just_audio/just_audio.dart';

import '../models/hm_streaming_data.dart';
import '../services/download_service.dart';
import '../services/playlist_download_service.dart';
import '../podcast/services/podcast_download_service.dart';
import '../services/library_service.dart';
import '../services/listening_history_service.dart';
import '../services/audio_proxy_server.dart';
import '../services/audio_stream_cache.dart';
import '../services/client_health.dart';
import '../services/error_log_service.dart';
import '../services/playback_engine.dart';
import '../services/playback_retry.dart';
import '../services/prefetch_queue.dart';
import '../services/stream_race.dart';
import '../services/quality_prefs.dart';
import '../services/queue_manager.dart';
import '../services/stream_service.dart';
import '../services/thumb_util.dart';
import '../services/track_rematch_service.dart';
import '../controllers/player_controller.dart';
import '../ui/ui_helpers.dart';
import '../util/log.dart';

Future<AudioHandler> initAudioService() async {
  return AudioService.init(
    builder: () => MyAudioHandler(),
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'com.ytplayer.audio',
      androidNotificationChannelName: 'Ember',
      // Monochrome status-bar icon (res/drawable/ic_stat_music.xml). Without
      // this, audio_service falls back to the full-color launcher icon, which
      // Android flattens to a solid white square in the notification.
      androidNotificationIcon: 'drawable/ic_stat_music',
      androidNotificationOngoing: true,
      androidStopForegroundOnPause: true,
    ),
  );
}

// ── Helpers ────────────────────────────────────────────────────────────────

/// Check if a stream URL has expired (30-minute safety buffer).
/// Mirrors HarmonyMusic's isExpired() util.
bool _isUrlExpired(String url) {
  final match = RegExp(r'expire=(\d+)').firstMatch(url);
  if (match != null) {
    final epoch = int.parse(match.group(1)!);
    return DateTime.now().millisecondsSinceEpoch ~/ 1000 + 1800 >= epoch;
  }
  return true; // assume expired if no expiry found
}

// ── MyAudioHandler ─────────────────────────────────────────────────────────

class MyAudioHandler extends BaseAudioHandler with GetxServiceMixin {
  int currentIndex = -1;
  int _consecutiveAutoSkips = 0;
  static const int _maxConsecutiveAutoSkips = 3;
  late String? currentSongUrl;

  /// Playback mode flag (loop ONE track on natural end). Orthogonal to the
  /// queue-loop flag (which lives on QueueManager). Persisted in Hive.
  bool loopModeEnabled = false;

  // ── Queue state ───────────────────────────────────────────────────────
  // Owned by QueueManager. Backward-compat getters for any historical
  // call site that reads these as instance fields on MyAudioHandler.
  final _queueMgr = QueueManager();
  bool get shuffleModeEnabled => _queueMgr.shuffleEnabled;
  bool get queueLoopModeEnabled => _queueMgr.queueLoopEnabled;

  /// Ids of the pending user-queued songs (the "Next in queue" section), for
  /// UI sectioning and session persistence.
  List<String> get userQueuedIds => _queueMgr.userQueuedIds;
  bool isUserQueued(String id) => _queueMgr.isUserQueued(id);

  Future<void> _persistStartupCaches() async {
    try {
      final prefs = Hive.box('AppPrefs');
      final netSig = await NetworkSignature.compute();
      await prefs.put(
        'clientHealthCache',
        _clientHealth.toMap(networkSig: netSig),
      );
      final sess = StreamProvider.exportSessionMap();
      if (sess != null) {
        await prefs.put('watchSessionCache', sess);
      }
    } catch (_) {}
  }

  /// Sanitized stream diagnostics for the current track ("Stats for nerds").
  /// Never exposes URLs, cookies, or tokens.
  Future<Map<String, dynamic>> getStreamStats() async {
    final q = queue.value;
    final item =
        (currentIndex >= 0 && currentIndex < q.length) ? q[currentIndex] : null;
    final ex = item?.extras ?? const <String, dynamic>{};
    final isProxy =
        ex['proxyUrl'] is String && (ex['proxyUrl'] as String).isNotEmpty;
    final rawUrl = ex['url'] as String? ?? '';
    final isLocal = rawUrl.startsWith('file://');
    return <String, dynamic>{
      'codec': (ex['codec'] as String?) ?? 'unknown',
      'bitrate': (ex['bitrate'] as num?)?.toInt() ?? 0,
      'route': isLocal
          ? 'local download'
          : ((ex['clientId'] as String?) ?? 'unknown'),
      'cacheHit': isLocal || (ex['cacheHit'] == true) || isProxy,
      'network': await NetworkSignature.compute(),
    };
  }

  /// The item that skipToNext / skipToPrevious would play, without any side
  /// effects — used to preview neighbouring artwork. Null at the queue edges.
  MediaItem? peekNextItem() {
    final idx = _queueMgr.peekNextIndex(queue.value, currentIndex);
    return (idx != null && idx >= 0 && idx < queue.value.length)
        ? queue.value[idx]
        : null;
  }

  MediaItem? peekPrevItem() {
    final idx = _queueMgr.peekPrevIndex(queue.value, currentIndex);
    return (idx != null && idx >= 0 && idx < queue.value.length)
        ? queue.value[idx]
        : null;
  }

  // ── Playback engine ───────────────────────────────────────────────────
  // Owns the AudioPlayer, the ConcatenatingAudioSource, the PlaybackPhase
  // state machine, the auto-advance listener, and the source factory.
  late final PlaybackEngine _engine;

  /// Backward-compat re-exports of engine state. UI / external readers can
  /// keep using these field names; they delegate to the engine now.
  PlaybackPhase get phase => _engine.phase;
  bool get isSongLoading => _engine.isSongLoading;

  MyAudioHandler() {
    _engine = PlaybackEngine(
      onTrackEnded: _triggerNext,
      // Hive boxes are opened in main.dart before AudioService.init().
      bufferSize: BufferSize.fromPref(Hive.box('AppPrefs').get('bufferSize')),
    );
    _engine.init();

    _notifyAboutPlaybackEvents();
    _listenForDurationChanges();

    final prefs = Hive.box('AppPrefs');
    loopModeEnabled = prefs.get('loopMode') ?? false;
    _queueMgr.shuffleEnabled = prefs.get('shuffleMode') ?? false;
    _queueMgr.queueLoopEnabled = prefs.get('queueLoopMode') ?? false;
    // Safe here: _engine.init() (above) has already constructed the player.
    _engine.setNormalizationEnabled(prefs.get('loudnessNormalization') ?? false);
  }

  // ── Playback event broadcasting ────────────────────────────────────────────
  // Bridges the AudioPlayer's PlaybackEvent stream into audio_service's
  // playbackState subject. The notification + lockscreen controls render
  // off this subject, so we must keep it current.

  final PlaybackRetryTracker _retryTracker = PlaybackRetryTracker();
  final ClientHealthTracker _clientHealth = ClientHealthTracker();
  final NetworkSignature _networkSig = NetworkSignature();
  final PrefetchCoordinator _prefetch = PrefetchCoordinator();
  final InFlightCoalescer<String, HMStreamingData> _inFlightUrls =
      InFlightCoalescer<String, HMStreamingData>();
  AudioStreamCache? _streamCache;
  AudioProxyServer? _proxyServer;
  StreamSubscription<PlaybackEvent>? _playbackEventSub;
  StreamSubscription<Duration?>? _durationSub;
  final Stopwatch _firstSoundSw = Stopwatch();
  String? _firstSoundVideoId;
  bool _handlingPlaybackError = false;

  void _markFirstSoundStart(String videoId) {
    _firstSoundVideoId = videoId;
    _firstSoundSw
      ..reset()
      ..start();
  }

  /// Non-blocking warmup run after the first frame paints:
  ///   1. Restores persisted anonymous watch session (`visitorData`, `sts`, 6h TTL).
  ///   2. Restores persisted route health (30m TTL, matching network signature).
  ///   3. Warms DNS + TLS to YouTube API host and starts loopback proxy/cache.
  Future<void> warmUpAfterFirstFrame() async {
    try {
      final prefs = Hive.box('AppPrefs');
      final rawSession = prefs.get('watchSessionCache');
      if (rawSession is Map) {
        StreamProvider.restoreSessionMap(rawSession);
      }
      final netSig = await NetworkSignature.compute();
      final rawHealth = prefs.get('clientHealthCache');
      if (rawHealth is Map) {
        _clientHealth.applyPersistedMap(
          Map<String, Object?>.from(rawHealth),
          currentNetworkSig: netSig,
        );
      }
      unawaited(StreamProvider.warmConnections());
      final directNoProxy =
          prefs.get('directStreamingNoProxy', defaultValue: false) == true;
      if (!directNoProxy) {
        unawaited(_ensureProxy());
      }
    } catch (e) {
      logD('startup', 'warmUpAfterFirstFrame failed (${e.runtimeType})');
    }
  }

  Future<AudioProxyServer?> _ensureProxy() async {
    try {
      final cache = _streamCache ??= await AudioStreamCache.instance();
      final proxy = _proxyServer ??= AudioProxyServer(
        cache: cache,
        client: StreamProvider.sharedHttpClient,
        ownsClient: false,
        networkSignatureProvider: NetworkSignature.compute,
        onMidStreamRefusal: (videoId, failedClientId) async {
          if (failedClientId != null && failedClientId.isNotEmpty) {
            _clientHealth.recordFailure(failedClientId);
          }
          final refreshed =
              await checkNGetUrl(videoId, generateNewUrl: true);
          final audio = refreshed.audio;
          if (!refreshed.playable || audio == null || audio.url.isEmpty) {
            return null;
          }
          return ProxyRefreshedRoute(
            url: audio.url,
            userAgent: refreshed.userAgent,
            clientId: refreshed.clientId,
            totalLength: audio.size > 0 ? audio.size : null,
          );
        },
      );
      await proxy.ensureStarted();
      return proxy;
    } catch (e) {
      logD('proxy', 'init failed (${e.runtimeType}) — falling back to direct');
      return null;
    }
  }

  Future<bool> _shouldSkipPreloadForDataSaver() async {
    final dataSaver = Hive.box('AppPrefs').get('dataSaver') == true;
    if (!dataSaver) return false;
    final sig = await NetworkSignature.compute();
    return RegExp(r'(^|\|)(rmnet|ccmni|pdp|wwan)').hasMatch(sig);
  }

  Future<void> _attachProxyExtra(MediaItem item, HMStreamingData streamInfo) async {
    final url = streamInfo.audio?.url ?? '';
    final directNoProxy = Hive.box('AppPrefs')
        .get('directStreamingNoProxy', defaultValue: false) == true;
    if (directNoProxy || url.isEmpty || url.startsWith('file://')) {
      item.extras?.remove('proxyUrl');
      return;
    }
    final proxy = await _ensureProxy();
    if (proxy == null) {
      item.extras?.remove('proxyUrl');
      return;
    }
    final size = streamInfo.audio?.size ?? 0;
    final uri = await proxy.registerAndUrl(
      videoId: item.id,
      upstreamUrl: url,
      userAgent: streamInfo.userAgent,
      clientId: streamInfo.clientId,
      totalLength: size > 0 ? size : null,
    );
    item.extras!['proxyUrl'] = uri.toString();
  }

  void _applyStreamExtras(MediaItem item, HMStreamingData streamInfo) {
    final extras = item.extras!;
    final audio = streamInfo.audio!;
    extras['url'] = audio.url;
    extras['codec'] = audio.audioCodec.name;
    extras['bitrate'] = audio.bitrate;
    extras['cacheHit'] = audio.url.startsWith('file://');
    extras.remove('proxyUrl');
    if (streamInfo.userAgent != null && streamInfo.userAgent!.isNotEmpty) {
      extras['userAgent'] = streamInfo.userAgent;
    } else {
      extras.remove('userAgent');
    }
    if (streamInfo.clientId != null && streamInfo.clientId!.isNotEmpty) {
      extras['clientId'] = streamInfo.clientId;
    } else {
      extras.remove('clientId');
    }
  }

  void _notifyAboutPlaybackEvents() {
    _playbackEventSub?.cancel();
    _playbackEventSub = _engine.player.playbackEventStream.listen(
      (PlaybackEvent event) {
        final playing = _engine.player.playing;
        final ps = _engine.player.processingState;
        if (ps == ProcessingState.ready && playing) {
          final q = queue.value;
          if (currentIndex >= 0 && currentIndex < q.length) {
            final cur = q[currentIndex];
            _retryTracker.reset(cur.id);
            final cid = cur.extras?['clientId'] as String?;
            if (cid != null && cid.isNotEmpty) {
              _clientHealth.recordSuccess(cid);
              unawaited(_persistStartupCaches());
            }
            if (_firstSoundSw.isRunning && _firstSoundVideoId == cur.id) {
              _firstSoundSw.stop();
              logD(
                'perf',
                'firstSound(${cur.id}): ${_firstSoundSw.elapsedMilliseconds}ms '
                    'client=${cid ?? "unknown"}',
              );
            }
          }
        }
        playbackState.add(playbackState.value.copyWith(
          controls: [
            MediaControl.skipToPrevious,
            playing ? MediaControl.pause : MediaControl.play,
            MediaControl.skipToNext,
          ],
          systemActions: const {MediaAction.seek},
          androidCompactActionIndices: const [0, 1, 2],
          processingState: isSongLoading
              ? AudioProcessingState.loading
              : {
                  ProcessingState.idle: AudioProcessingState.idle,
                  ProcessingState.loading: AudioProcessingState.loading,
                  ProcessingState.buffering: AudioProcessingState.buffering,
                  ProcessingState.ready: AudioProcessingState.ready,
                  ProcessingState.completed: AudioProcessingState.completed,
                }[ps]!,
          playing: playing,
          updatePosition: _engine.player.position,
          bufferedPosition: _engine.player.bufferedPosition,
          speed: _engine.player.speed,
          queueIndex: currentIndex,
        ));
      },
      onError: (Object e, StackTrace st) async {
        if (_handlingPlaybackError) return;
        _handlingPlaybackError = true;
        try {
          final q = queue.value;
          final idx = currentIndex;
          final song = (idx >= 0 && idx < q.length) ? q[idx] : null;
          final videoId = song?.id ?? '';
          final clientId = song?.extras?['clientId'] as String?;

          if (videoId.isEmpty) {
            logD('handler',
                'playbackEvent error (${e.runtimeType}: $e) — no active track');
            await _engine.player.stop();
            return;
          }

          final isOffline = PlaybackFailureClassifier.isNetworkError(e);
          if (clientId != null && clientId.isNotEmpty && !isOffline) {
            _clientHealth.recordFailure(clientId);
          }
          final retry = _retryTracker.recordFailure(
            videoId: videoId,
            clientId: clientId,
          );
          unawaited(ErrorLogService.instance.recordPlaybackFailure(
            videoId: videoId,
            route: clientId,
            step: ErrorLogService.classifyStep(e),
            retryCount: retry.attempt,
            detail: isOffline ? 'offline' : 'player error',
          ));
          if (!isOffline && retry.canRetry) {
            logD(
              'handler',
              'playbackEvent error (${e.runtimeType}) on $videoId '
                  'via ${clientId ?? "unknown"} — retry '
                  '${retry.attempt}/${PlaybackRetryTracker.maxRetries} '
                  '(skipping ${retry.skipClients})',
            );
            final curPos = _engine.player.position;
            await _engine.player.stop();
            // Release guard before awaiting playByIndex so errors emitted
            // by the retried source itself are NOT swallowed.
            _handlingPlaybackError = false;
            await customAction('playByIndex', {
              'index': idx,
              'newUrl': true,
              'skipClients': retry.skipClients.toList(),
            });
            if (curPos > Duration.zero && idx == currentIndex) {
              await _engine.player.seek(curPos, index: 0);
            }
            return;
          }

          final failureMessage = PlaybackFailureClassifier.classify(
            error: e,
            allRoutesFailed: retry.skipClients.length >= 2,
          );
          unawaited(ErrorLogService.instance.recordPlaybackFailure(
            videoId: videoId,
            route: clientId,
            step: 'retry_cap',
            retryCount: retry.attempt,
            detail: failureMessage,
          ));
          logD(
            'handler',
            'playbackEvent error (${e.runtimeType}) on $videoId — '
                'stopping ($failureMessage)',
          );
          await _engine.player.stop();
          currentSongUrl = null;
          _engine.setPhase(PlaybackPhase.error, reason: 'retry cap reached');
          playbackState.add(playbackState.value.copyWith(
            processingState: AudioProcessingState.error,
            playing: false,
            errorMessage: failureMessage,
          ));

          final retryIndex = idx;
          if (Get.isRegistered<PlayerController>()) {
            Get.find<PlayerController>().notifyError(
              failureMessage,
              onRetry: () {
                _retryTracker.reset(videoId);
                customAction('playByIndex', {
                  'index': retryIndex,
                  'newUrl': true,
                });
              },
            );
          }

          // Advance to next queue item only when online (offline skips hammering),
          // and cap consecutive auto-skips at 3 so outages don't loop the queue.
          if (!isOffline &&
              idx + 1 < q.length &&
              _consecutiveAutoSkips < _maxConsecutiveAutoSkips) {
            _consecutiveAutoSkips++;
            _handlingPlaybackError = false;
            await customAction('playByIndex', {'index': idx + 1});
          } else {
            _consecutiveAutoSkips = 0;
          }
        } finally {
          _handlingPlaybackError = false;
        }
      },
    );
  }

  // The auto-advance trigger lives on the engine. When the engine detects
  // the current source is within 200ms of duration during active playback,
  // it transitions phase to 'ended' and invokes this callback. We then
  // decide whether to loop the current source or advance the queue.
  Future<void> _triggerNext() async {
    if (loopModeEnabled) {
      await _engine.player.seek(Duration.zero);
      if (!_engine.player.playing) _engine.player.play();
      _engine.setPhase(PlaybackPhase.playing, reason: 'loop replay');
      return;
    }
    await skipToNext();
    // Phase is advanced inside playByIndex when the new source is ready,
    // or set to 'ready' by skipToNext's exhausted-queue branch.
  }

  /// Live duration stream from the underlying audio player.
  Stream<Duration?> get durationStream => _engine.player.durationStream;

  void _listenForDurationChanges() {
    _durationSub?.cancel();
    _durationSub = _engine.player.durationStream.listen((duration) async {
      final currQueue = queue.value;
      final idx = currentIndex;
      if (idx < 0 || idx >= currQueue.length) return;
      if (duration == null || duration <= Duration.zero) return;
      final currentSong = currQueue[idx];
      if (currentSong.duration == null ||
          currentSong.duration! <= Duration.zero ||
          (currentSong.duration! - duration).abs() >
              const Duration(seconds: 1)) {
        final updated = currentSong.copyWith(duration: duration);
        currQueue[idx] = updated;
        mediaItem.add(updated);
      }
    });
  }

  // ── Queue management ───────────────────────────────────────────────────────

  @override
  Future<void> addQueueItems(List<MediaItem> mediaItems) async {
    // Dedup against the current queue. Two recommendation paths
    // (playWithRecommendations and AutoplayOrchestrator) can race on the
    // same seed and both try to append the same list — without this
    // filter, songs end up repeated in identical order. Also filters
    // dupes within the incoming batch itself.
    final existingIds = queue.value.map((m) => m.id).toSet();
    final filtered = <MediaItem>[];
    for (final item in mediaItems) {
      if (existingIds.add(item.id)) filtered.add(item);
    }
    if (filtered.isEmpty) return;
    final newQueue = queue.value..addAll(filtered);
    queue.add(newQueue);
    _queueMgr.onItemsAdded(filtered);
  }

  @override
  Future<void> addQueueItem(MediaItem mediaItem) async {
    // Silently skip if this track is already queued. See addQueueItems
    // comment for the race this prevents.
    if (queue.value.any((m) => m.id == mediaItem.id)) return;
    _queueMgr.onItemsAdded([mediaItem]);
    final newQueue = queue.value..add(mediaItem);
    queue.add(newQueue);
  }

  @override
  Future<void> removeQueueItem(MediaItem mediaItem) async {
    _queueMgr.onItemRemoved(mediaItem.id);
    final currQueue = queue.value;
    final currSong = this.mediaItem.value;
    final idx = currQueue.indexOf(mediaItem);
    if (currentIndex > idx) currentIndex -= 1;
    currQueue.remove(mediaItem);
    queue.add(currQueue);
    this.mediaItem.add(currSong);
  }

  /// Reorders an item within the live playback queue without interrupting
  /// the currently playing track. Keeps [currentIndex] pinned to the active
  /// song and notifies stream listeners.
  Future<void> moveQueueItem(int oldIndex, int newIndex) async {
    final list = List<MediaItem>.from(queue.value);
    if (oldIndex < 0 ||
        oldIndex >= list.length ||
        newIndex < 0 ||
        newIndex >= list.length ||
        oldIndex == newIndex) {
      return;
    }
    final moved = list.removeAt(oldIndex);
    list.insert(newIndex, moved);
    if (currentIndex == oldIndex) {
      currentIndex = newIndex;
    } else if (oldIndex < currentIndex && newIndex >= currentIndex) {
      currentIndex -= 1;
    } else if (oldIndex > currentIndex && newIndex <= currentIndex) {
      currentIndex += 1;
    }
    queue.add(list);
  }

  @override
  Future<void> updateQueue(List<MediaItem> queue) async {
    final newQueue = this.queue.value..replaceRange(0, this.queue.value.length, queue);
    this.queue.add(newQueue);
  }

  // ── Playback controls ─────────────────────────────────────────────────────

  @override
  Future<void> play() async {
    if (currentSongUrl == null) {
      await customAction('playByIndex', {'index': currentIndex});
      return;
    }
    await _engine.player.play();
    _engine.setPhase(PlaybackPhase.playing, reason: 'user play');
  }

  @override
  Future<void> pause() async {
    await _engine.player.pause();
    // Only transition if we were actually playing — pause from non-playing
    // states (loading, ended) is a no-op for phase.
    if (_engine.phase == PlaybackPhase.playing) {
      _engine.setPhase(PlaybackPhase.ready, reason: 'user pause');
    }
  }

  @override
  Future<void> seek(Duration position) => _engine.player.seek(position);

  @override
  Future<void> stop() async {
    _prefetch.cancel();
    await _engine.player.stop();
    _engine.setPhase(PlaybackPhase.idle, reason: 'user stop');
    // Stop local loopback proxy when nothing is playing; restarts on demand.
    unawaited(_proxyServer?.dispose());
    _proxyServer = null;
    return super.stop();
  }

  @override
  Future<void> skipToQueueItem(int index) async {
    if (index < 0 || index >= queue.value.length) return;
    await customAction('playByIndex', {'index': index});
  }

  @override
  Future<void> skipToNext() async {
    final index = _getNextSongIndex();
    if (index != currentIndex) {
      if (_engine.player.position != Duration.zero) {
        await _engine.player.seek(Duration.zero);
      }
      await customAction('playByIndex', {'index': index});
      return;
    }
    // Queue exhausted. Behavior depends on what triggered the skip:
    //   - phase == ended: song ended naturally, queue is out of tracks.
    //     Pause and reset to start so the user can replay.
    //   - otherwise: user pressed "next" mid-playback with no next track.
    //     Do nothing — keep playing. Restarting the current song is a
    //     confusing default ("I asked for forward, you went backward").
    if (_engine.phase == PlaybackPhase.ended) {
      await _engine.player.pause();
      await _engine.player.seek(Duration.zero);
      _engine.setPhase(PlaybackPhase.ready,
          reason: 'queue exhausted at end of song');
    }
  }

  // How far into the current track "previous" restarts it instead of going
  // back a song. Standard music-player behavior (Spotify/Apple use ~3s).
  static const _prevRestartThresholdMs = 3000;

  @override
  Future<void> skipToPrevious() async {
    // If we're past the threshold, restart the current song rather than
    // jumping back. Await the seek so the position/progress bar is actually
    // at zero before we return (an un-awaited seek can flash the old time).
    if (_engine.player.position.inMilliseconds > _prevRestartThresholdMs) {
      await _engine.player.seek(Duration.zero);
      return;
    }
    await _engine.player.seek(Duration.zero);
    final index = _getPrevSongIndex();
    if (index != currentIndex) {
      await customAction('playByIndex', {'index': index});
    }
  }

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) async {
    loopModeEnabled = repeatMode != AudioServiceRepeatMode.none;
    Hive.box('AppPrefs').put('loopMode', loopModeEnabled);
  }

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) async {
    if (shuffleMode == AudioServiceShuffleMode.none) {
      _queueMgr.disableShuffle();
    } else {
      _queueMgr.enableShuffle(queue.value, currentIndex);
    }
    Hive.box('AppPrefs').put('shuffleMode', _queueMgr.shuffleEnabled);
  }

  // ── Index helpers ─────────────────────────────────────────────────────────

  // Navigation delegates to QueueManager. QueueManager returns null when
  // the queue is exhausted; we preserve the legacy "return currentIndex
  // on exhaustion" contract here because skipToNext/skipToPrevious rely
  // on the index==currentIndex check to detect that case.
  int _getNextSongIndex() {
    return _queueMgr.nextIndex(queue.value, currentIndex) ?? currentIndex;
  }

  int _getPrevSongIndex() {
    return _queueMgr.prevIndex(queue.value, currentIndex) ?? currentIndex;
  }

  // ── Prefetch next song URL ────────────────────────────────────────────────
  // Called after playByIndex so the next song's URL is already in Hive
  // cache when the user skips or the song ends — zero loading delay.

  // Resolution failures are usually YouTube pushing back on this IP, not a
  // problem with one specific track. Prefetching straight through a failure is
  // what turns a single bad resolve into a rate-limit spiral: every skip fires
  // another round of requests. Pause speculative work for a while instead —
  // on-demand playback still resolves normally.
  static const _prefetchCooldown = Duration(minutes: 2);
  DateTime? _prefetchPausedUntil;

  void _prefetchNext() {
    try {
      final pausedUntil = _prefetchPausedUntil;
      if (pausedUntil != null && DateTime.now().isBefore(pausedUntil)) {
        logD('url', 'prefetch skipped — cooling down after a failure');
        return;
      }
      final q = queue.value;
      if (q.isEmpty) return;
      final candidates = <String>[];
      // Shuffle-aware peek (non-mutating) for the next song that will actually
      // play, plus the following item in order so back-to-back skips are instant.
      final firstIdx = _queueMgr.peekNextIndex(q, currentIndex);
      if (firstIdx != null && firstIdx >= 0 && firstIdx < q.length) {
        candidates.add(q[firstIdx].id);
        final secondIdx = firstIdx + 1;
        if (secondIdx >= 0 && secondIdx < q.length) {
          candidates.add(q[secondIdx].id);
        }
      }
      if (candidates.isEmpty) return;
      // Fire and forget — resolves and pre-validates in the background without
      // blocking the current song. Cancels automatically on queue changes.
      unawaited(
        _prefetch.run(
          videoIds: candidates,
          resolveAndValidate: (videoId, isCancelled) async {
            if (isCancelled()) return false;
            return _warmCache(videoId, isCancelled: isCancelled);
          },
        ),
      );
    } catch (e) {
      logD('url', 'prefetch scheduling failed (${e.runtimeType})');
    }
  }

  Future<bool> _warmCache(
    String videoId, {
    bool Function()? isCancelled,
  }) async {
    try {
      final data = await checkNGetUrl(videoId);
      if (!data.playable) {
        _pausePrefetch();
        return false;
      }
      final url = data.audio?.url ?? '';
      if (url.isNotEmpty && !url.startsWith('file://')) {
        if (isCancelled?.call() == true) return false;
        if (!await _shouldSkipPreloadForDataSaver()) {
          final cache = _streamCache ??= await AudioStreamCache.instance();
          final size = data.audio?.size ?? 0;
          await cache.preloadPrefix(
            videoId: videoId,
            url: url,
            userAgent: data.userAgent,
            clientId: data.clientId,
            networkSig: await NetworkSignature.compute(),
            totalLength: size > 0 ? size : null,
            client: StreamProvider.sharedHttpClient,
            isCancelled: isCancelled,
          );
        }
      }
      return true;
    } catch (_) {
      _pausePrefetch();
      return false;
    }
  }

  void _pausePrefetch() {
    _prefetchPausedUntil = DateTime.now().add(_prefetchCooldown);
  }

  // ── Repairing an unplayable saved track ──────────────────────────────────

  /// Try to find and adopt a working replacement for a track YouTube refuses.
  ///
  /// Only reached when the resolver reported a definitive UNPLAYABLE, which is
  /// the signature of an import's fuzzy match having landed on a video that
  /// can't be served — not of a network or rate-limit problem.
  ///
  /// Returns the replacement item together with its ALREADY-RESOLVED stream,
  /// so the caller plays it without a second round-trip. Null when nothing
  /// suitable was found, in which case the caller falls through to its normal
  /// error handling.
  ///
  /// The swap is persisted through LibraryService, whose save path fires
  /// onChanged — so for a signed-in user the corrected id reaches Supabase via
  /// the existing debounced full-state push. No remote write happens here.
  Future<({MediaItem item, HMStreamingData stream})?> _repairUnplayable(
      MediaItem song) async {
    final result = await TrackRematchService.find(
      title: song.title,
      artist: song.artist ?? '',
      badVideoId: song.id,
      resolve: (id) => checkNGetUrl(id),
    );
    if (result == null) return null;

    // 0 rewritten is normal and not a failure: the track may be playing from
    // search, radio, or a generated mix rather than from a saved playlist.
    // The in-memory swap below still applies for this session.
    final rewritten = LibraryService.replaceVideoId(
      song.id,
      result.videoId,
      thumbnail: result.thumbnail,
      duration: result.duration,
    );
    logD('rematch',
        '${song.id} -> ${result.videoId}: $rewritten library entries updated');

    // The old extras carry a stream URL belonging to the id we just replaced.
    final extras = Map<String, dynamic>.from(song.extras ?? const {});
    extras.remove('url');

    // Must go through ThumbUtil at the `art` tier, exactly as _mediaItem()
    // does for every other track: artUri feeds the notification/lockscreen,
    // and the stored thumbnail is only tile-sized.
    final art = result.thumbnail.isEmpty
        ? null
        : Uri.tryParse(ThumbUtil.get(result.thumbnail, ThumbnailSize.art));
    final item = art == null
        ? song.copyWith(id: result.videoId, extras: extras)
        : song.copyWith(id: result.videoId, artUri: art, extras: extras);

    return (item: item, stream: result.stream);
  }

  // ── URL resolution — mirrors HarmonyMusic's checkNGetUrl() ───────────────
  // Priority: cached file → downloaded file → cached URL → fresh Isolate fetch

  Future<HMStreamingData> checkNGetUrl(
    String videoId, {
    bool generateNewUrl = false,
    Set<String> skipClients = const {},
  }) async {
    logD('url', 'checkNGetUrl($videoId) start');
    final urlCacheBox = Hive.box('SongsUrlCache');
    final qualityPref = readQualityPref();

    // 0. Offline download — highest priority. If the track is downloaded,
    //    play straight off disk and never touch the network.
    final offlineUrl = DownloadService.playbackUrlFor(videoId);
    if (offlineUrl != null) {
      return HMStreamingData(
        playable: true,
        statusMSG: 'OK',
        formats: [
          Audio(
            itag: 140,
            audioCodec: Codec.mp4a,
            bitrate: 0,
            duration: 0,
            loudnessDb: DownloadService.loudnessFor(videoId),
            url: offlineUrl,
            size: 0,
          ),
        ],
      );
    }

    // 0b. Playlist offline download — same offline-first benefit, but stored
    //     separately so it never shows up in the Downloads tab.
    final playlistOfflineUrl = PlaylistDownloadService.playbackUrlFor(videoId);
    if (playlistOfflineUrl != null) {
      return HMStreamingData(
        playable: true,
        statusMSG: 'OK',
        formats: [
          Audio(
            itag: 140,
            audioCodec: Codec.mp4a,
            bitrate: 0,
            duration: 0,
            loudnessDb: PlaylistDownloadService.loudnessFor(videoId),
            url: playlistOfflineUrl,
            size: 0,
          ),
        ],
      );
    }

    // 0c. Podcast offline download — same offline-first path as 0/0b, but
    //     kept in the podcast store so episodes never appear in the music
    //     Downloads tab and clearing one store never deletes the other.
    final podcastOfflineUrl = PodcastDownloadService.playbackUrlFor(videoId);
    if (podcastOfflineUrl != null) {
      return HMStreamingData(
        playable: true,
        statusMSG: 'OK',
        formats: [
          Audio(
            itag: 140,
            audioCodec: Codec.mp4a,
            bitrate: 0,
            duration: 0,
            loudnessDb: PodcastDownloadService.loudnessFor(videoId),
            url: podcastOfflineUrl,
            size: 0,
          ),
        ],
      );
    }

    // Reset per-session client health and keep-alive HTTP client when the active network changes.
    if (await _networkSig.hasChanged()) {
      _clientHealth.reset();
      StreamProvider.resetNetworkState();
      _proxyServer?.updateClient(StreamProvider.sharedHttpClient);
      logD('health', 'network changed — reset client health & HTTP session');
    }

    // 1. Check if URL is cached and still valid
    if (urlCacheBox.containsKey(videoId) && !generateNewUrl) {
      final cached = urlCacheBox.get(videoId);
      if (cached is Map && !_isUrlExpired(_cachedUrl(cached))) {
        final data = HMStreamingData.fromJson(Map<String, dynamic>.from(cached));
        data.setQualityPref(qualityPref);
        return data;
      }
    }

    // 2. Coalesce concurrent resolves for the same videoId so prefetch and
    //    playByIndex share a single in-flight Future.
    Future<HMStreamingData> resolveFresh() async {
      logD('url', 'checkNGetUrl($videoId): cache miss — fetching '
          '(newUrl=$generateNewUrl)');
      final prefs = Hive.box('AppPrefs');
      final cachedVisitor = prefs.get('ytVisitorData') as String?;
      final provider = await StreamProvider.fetch(
        videoId,
        visitorData: cachedVisitor,
        skipClients: skipClients,
        healthMap: _clientHealth.toMap(),
      );
      final json = provider.hmStreamingData;
      final returnedHealth = json['healthMap'];
      if (returnedHealth is Map) {
        _clientHealth.applyMap(Map<String, Object?>.from(returnedHealth));
      }
      final data = HMStreamingData.fromJson(json);
      final url = data.audio?.url ?? '';
      logD('url', 'checkNGetUrl($videoId): playable=${data.playable} '
          'client="${data.clientId ?? ""}" status="${data.statusMSG}" '
          'hasUrl=${url.isNotEmpty}');

      final visitor = json['visitorData'] as String?;
      if (visitor != null && visitor != cachedVisitor) {
        prefs.put('ytVisitorData', visitor);
      }

      if (data.playable) {
        urlCacheBox.put(videoId, json);
      }

      data.setQualityPref(qualityPref);
      return data;
    }

    if (!generateNewUrl && skipClients.isEmpty) {
      return _inFlightUrls.run(videoId, resolveFresh);
    }
    return resolveFresh();
  }

  /// Pull any stream URL out of a cached entry to run the expiry check against.
  /// Handles both the current `formats` list shape and the legacy low/high one.
  String _cachedUrl(Map cached) {
    final formats = cached['formats'];
    if (formats is List && formats.isNotEmpty) {
      return (formats.first as Map?)?['url'] ?? '';
    }
    return cached['highQualityAudio']?['url'] ??
        cached['lowQualityAudio']?['url'] ??
        '';
  }

  // ── Android Auto browsing ──────────────────────────────────────────────────
  // audio_service already runs a MediaBrowserService (the AudioService declared
  // in AndroidManifest extends MediaBrowserServiceCompat) and exposes it to
  // Android Auto via the MediaBrowserService intent-filter + the car meta-data
  // in the manifest. So Android Auto support is purely a matter of answering the
  // browse tree here — there is NO second player and NO second service. A song
  // tapped in the car routes through the same customAction('playAllFrom') the
  // in-app UI uses, so the queue / engine / playbackState are identical and the
  // phone and car stay in sync automatically (it's one ExoPlayer).
  //
  // Tree (mirrors the app's Library → Playlists):
  //   root           → [ "Playlists" ]
  //   playlists      → one browsable node per LocalPlaylist
  //   playlist/<id>  → one playable node per track
  static const _rootId = 'root';
  static const _playlistsId = 'playlists';
  static const _recentId = 'recent';
  static const _likedId = 'liked';
  static const _downloadsId = 'downloads';
  static const _playlistPrefix = 'playlist/';
  static const _songPrefix = 'song/';

  LocalPlaylist? _playlistById(String id) {
    for (final p in LibraryService.getPlaylists()) {
      if (p.id == id) return p;
    }
    return null;
  }

  @override
  Future<List<MediaItem>> getChildren(String parentMediaId,
      [Map<String, dynamic>? options]) async {
    // Top level: Recent, Liked, Downloads, and Playlists folders.
    if (parentMediaId == _rootId) {
      return const [
        MediaItem(id: _recentId, title: 'Recent', playable: false),
        MediaItem(id: _likedId, title: 'Liked', playable: false),
        MediaItem(id: _downloadsId, title: 'Downloads', playable: false),
        MediaItem(id: _playlistsId, title: 'Playlists', playable: false),
      ];
    }

    if (parentMediaId == _recentId) {
      return ListeningHistoryService.recent(limit: 40)
          .map((e) => MediaItem(
                id: '$_songPrefix$_recentId/${e.videoId}',
                title: prettyTitle(e.title),
                artist: e.artist,
                artUri: e.thumbnail.isNotEmpty
                    ? Uri.tryParse(ThumbUtil.get(e.thumbnail, ThumbnailSize.art))
                    : null,
                playable: true,
              ))
          .toList();
    }

    if (parentMediaId == _likedId) {
      return LibraryService.getLiked()
          .map((t) => MediaItem(
                id: '$_songPrefix$_likedId/${t.videoId}',
                title: prettyTitle(t.title),
                artist: t.artist,
                duration:
                    t.durationValue == Duration.zero ? null : t.durationValue,
                artUri: t.thumbnail.isNotEmpty
                    ? Uri.tryParse(ThumbUtil.get(t.thumbnail, ThumbnailSize.art))
                    : null,
                playable: true,
              ))
          .toList();
    }

    if (parentMediaId == _downloadsId) {
      return DownloadService.getDownloads()
          .map((t) => MediaItem(
                id: '$_songPrefix$_downloadsId/${t.videoId}',
                title: prettyTitle(t.title),
                artist: t.artist,
                duration:
                    t.durationValue == Duration.zero ? null : t.durationValue,
                artUri: t.thumbnail.isNotEmpty
                    ? Uri.tryParse(ThumbUtil.get(t.thumbnail, ThumbnailSize.art))
                    : null,
                playable: true,
              ))
          .toList();
    }

    // The "Playlists" folder: one browsable node per saved playlist.
    if (parentMediaId == _playlistsId) {
      return LibraryService.getPlaylists()
          .map((p) => MediaItem(
                id: '$_playlistPrefix${p.id}',
                title: p.name,
                playable: false,
                artUri: p.thumbnailUrl.isNotEmpty
                    ? Uri.tryParse(
                        ThumbUtil.get(p.thumbnailUrl, ThumbnailSize.card))
                    : null,
              ))
          .toList();
    }

    // A specific playlist: its tracks, each playable.
    if (parentMediaId.startsWith(_playlistPrefix)) {
      final id = parentMediaId.substring(_playlistPrefix.length);
      final playlist = _playlistById(id);
      if (playlist == null) return [];
      return playlist.tracks
          .map((t) => MediaItem(
                // Encode the playlist context so playFromMediaId can rebuild the
                // queue from the right playlist (queue items themselves still use
                // the bare videoId via toMediaItem()).
                id: '$_songPrefix$id/${t.videoId}',
                title: prettyTitle(t.title),
                artist: t.artist,
                duration:
                    t.durationValue == Duration.zero ? null : t.durationValue,
                artUri: t.thumbnail.isNotEmpty
                    ? Uri.tryParse(
                        ThumbUtil.get(t.thumbnail, ThumbnailSize.art))
                    : null,
                playable: true,
              ))
          .toList();
    }

    return const [];
  }

  @override
  Future<MediaItem?> getMediaItem(String mediaId) async {
    if (mediaId == _recentId) {
      return const MediaItem(id: _recentId, title: 'Recent', playable: false);
    }
    if (mediaId == _likedId) {
      return const MediaItem(id: _likedId, title: 'Liked', playable: false);
    }
    if (mediaId == _downloadsId) {
      return const MediaItem(
          id: _downloadsId, title: 'Downloads', playable: false);
    }
    if (mediaId == _playlistsId) {
      return const MediaItem(
          id: _playlistsId, title: 'Playlists', playable: false);
    }
    if (mediaId.startsWith(_playlistPrefix)) {
      final p = _playlistById(mediaId.substring(_playlistPrefix.length));
      if (p != null) {
        return MediaItem(id: mediaId, title: p.name, playable: false);
      }
    }
    return null;
  }

  @override
  Future<void> playFromMediaId(String mediaId,
      [Map<String, dynamic>? extras]) async {
    // Only song nodes are playable: 'song/<playlistId>/<videoId>'.
    if (!mediaId.startsWith(_songPrefix)) return;
    final rest = mediaId.substring(_songPrefix.length);
    final sep = rest.indexOf('/');
    if (sep == -1) return;
    final playlistId = rest.substring(0, sep);
    final videoId = rest.substring(sep + 1);

    List<MediaItem> items = const [];
    var startIndex = -1;
    if (playlistId == _recentId) {
      final entries = ListeningHistoryService.recent(limit: 40);
      items = entries
          .map((e) => MediaItem(
                id: e.videoId,
                title: e.title,
                artist: e.artist,
                artUri: e.thumbnail.isNotEmpty ? Uri.tryParse(e.thumbnail) : null,
                extras: {'url': ''},
              ))
          .toList();
      startIndex = entries.indexWhere((e) => e.videoId == videoId);
    } else if (playlistId == _likedId) {
      final tracks = LibraryService.getLiked();
      items = tracks.map((t) => t.toMediaItem()).toList();
      startIndex = tracks.indexWhere((t) => t.videoId == videoId);
    } else if (playlistId == _downloadsId) {
      final tracks = DownloadService.getDownloads();
      items = tracks.map((t) => t.toMediaItem()).toList();
      startIndex = tracks.indexWhere((t) => t.videoId == videoId);
    } else {
      final playlist = _playlistById(playlistId);
      if (playlist == null || playlist.tracks.isEmpty) return;
      items = playlist.tracks.map((t) => t.toMediaItem()).toList();
      startIndex = playlist.tracks.indexWhere((t) => t.videoId == videoId);
    }
    if (items.isEmpty) return;
    if (startIndex < 0) startIndex = 0;

    // Exact same path the in-app "play this playlist from this track" uses —
    // one queue, one engine, one playbackState shared with the phone UI.
    await customAction(
        'playAllFrom', {'items': items, 'startIndex': startIndex});
  }

  // ── customAction — internal command bus ───────────────────────────────────
  // All complex operations go through here (mirrors HarmonyMusic's pattern).

  @override
  Future<void> customAction(String name,
      [Map<String, dynamic>? extras]) async {
    switch (name) {

      // ── Play a song by queue index ──────────────────────────────────────
      case 'playByIndex':
        final songIndex = extras!['index'] as int;
        currentIndex = songIndex;
        final isNewUrl = extras['newUrl'] ?? false;
        final song = queue.value[currentIndex];
        _prefetch.cancel();
        _markFirstSoundStart(song.id);

        // A song became current — drop any user-queued items now behind it
        // (played or skipped past), keeping the user section == pending run.
        _queueMgr.pruneConsumed(queue.value, currentIndex);

        // Set phase BEFORE teardown awaits. _playList.clear() emits
        // ProcessingState.completed (just_audio treats an emptied
        // ConcatenatingAudioSource as "all consumed"). If we set phase
        // after, the canonical track-end listener fires on that spurious
        // completed and causes a double-advance.
        _engine.setPhase(PlaybackPhase.loading, reason: 'playByIndex start');

        // ── Stop current playback IMMEDIATELY so old song never bleeds ──
        // Pause + clear BEFORE the async URL fetch. Without this,
        // just_audio keeps playing the old source while we await
        // checkNGetUrl(), causing the old song to bleed briefly.
        await _engine.player.pause();
        await _engine.clearForReload();
        currentSongUrl = null;
        playbackState.add(playbackState.value.copyWith(
          processingState: AudioProcessingState.loading,
          playing: false,
        ));
        mediaItem.add(song);

        // Fetch URL (cached or fresh) — now happens with player fully stopped
        final skipClients =
            ((extras['skipClients'] as List?)?.cast<String>() ?? const [])
                .toSet();
        var streamInfo = await checkNGetUrl(
          song.id,
          generateNewUrl: isNewUrl,
          skipClients: skipClients,
        );

        // Guard: user may have skipped again while we were fetching
        if (songIndex != currentIndex) return;

        // YouTube refused this exact video. If the id came from an import's
        // fuzzy match it may simply be the wrong one for a song that is
        // otherwise available, so try to repair it in place before failing.
        var track = song;
        if (!streamInfo.playable &&
            TrackRematchService.shouldRematch(streamInfo.lastStatus)) {
          final repaired = await _repairUnplayable(song);
          if (songIndex != currentIndex) return; // user moved on mid-repair
          if (repaired != null) {
            track = repaired.item;
            streamInfo = repaired.stream;
            final q = queue.value;
            if (currentIndex >= 0 && currentIndex < q.length) {
              q[currentIndex] = track;
              queue.add(q);
            }
            mediaItem.add(track);
          }
        }

        if (!streamInfo.playable) {
          currentSongUrl = null;
          _engine.setPhase(PlaybackPhase.error,
              reason: 'playByIndex unplayable');
          unawaited(ErrorLogService.instance.recordPlaybackFailure(
            videoId: track.id,
            route: streamInfo.clientId,
            step: streamInfo.lastStatus,
            retryCount: _retryTracker.attemptsFor(track.id),
            detail: 'playByIndex: ${streamInfo.statusMSG}',
          ));
          Get.find<PlayerController>().notifyError(streamInfo.statusMSG);
          playbackState.add(playbackState.value.copyWith(
            processingState: AudioProcessingState.error,
            errorMessage: streamInfo.statusMSG,
          ));
          return;
        }

        _applyStreamExtras(track, streamInfo);
        await _attachProxyExtra(track, streamInfo);
        currentSongUrl = track.extras!['url'] as String;
        await _engine.loadCurrent(_engine.createSource(track));

        _engine.setPhase(PlaybackPhase.ready,
            reason: 'playByIndex source ready');
        playbackState
            .add(playbackState.value.copyWith(queueIndex: currentIndex));

        // Unconditional: the engine stores loudness even when normalization
        // is off, so toggling it mid-track applies the right gain at once.
        _engine.applyLoudness(streamInfo.audio!.loudnessDb);

        await _engine.player.play();
        _engine.setPhase(PlaybackPhase.playing,
            reason: 'playByIndex playing');

        // Silently prefetch the next song's URL into cache
        _prefetchNext();
        break;

      // ── Load a single song and play immediately ─────────────────────────
      case 'setSourceNPlay':
        final song = extras!['mediaItem'] as MediaItem;
        _prefetch.cancel();
        _markFirstSoundStart(song.id);
        _engine.setPhase(PlaybackPhase.loading,
            reason: 'setSourceNPlay start');
        currentIndex = 0;
        await _engine.clearForReload();
        mediaItem.add(song);
        queue.add([song]);
        _queueMgr.resetUserQueue(); // fresh single-song playback

        final streamInfo = await checkNGetUrl(song.id);

        if (!streamInfo.playable) {
          currentSongUrl = null;
          // Debug aid: log the YouTube URL of the song that failed to play so
          // unplayable (removed / region-locked / private) videos can be
          // identified. Compiled out of release builds.


          _engine.setPhase(PlaybackPhase.error,
              reason: 'setSourceNPlay unplayable');
          unawaited(ErrorLogService.instance.recordPlaybackFailure(
            videoId: song.id,
            route: streamInfo.clientId,
            step: streamInfo.lastStatus,
            retryCount: _retryTracker.attemptsFor(song.id),
            detail: 'setSourceNPlay: ${streamInfo.statusMSG}',
          ));
          Get.find<PlayerController>().notifyError(streamInfo.statusMSG);
          // Broadcast the error state so the UI leaves the loading spinner.
          // Without this, isSongLoading keeps the last-pushed processingState
          // pinned to `loading` (no further playbackEvent fires after this
          // early return), so a tapped-but-unplayable song spins forever.
          // The other play paths (playByIndex/playAllFrom/playShuffled) already
          // do this; setSourceNPlay was the one that didn't.
          playbackState.add(playbackState.value.copyWith(
            processingState: AudioProcessingState.error,
            playing: false,
            errorMessage: streamInfo.statusMSG,
          ));
          return;
        }

        _applyStreamExtras(song, streamInfo);
        await _attachProxyExtra(song, streamInfo);
        currentSongUrl = song.extras!['url'] as String;
        await _engine.loadCurrent(_engine.createSource(song));
        _engine.setPhase(PlaybackPhase.ready,
            reason: 'setSourceNPlay source ready');

        // Unconditional: the engine stores loudness even when normalization
        // is off, so toggling it mid-track applies the right gain at once.
        _engine.applyLoudness(streamInfo.audio!.loudnessDb);

        await _engine.player.play();
        _engine.setPhase(PlaybackPhase.playing,
            reason: 'setSourceNPlay playing');
        break;

      // ── Reorder queue ───────────────────────────────────────────────────
      case 'reorderQueue':
        _prefetch.cancel();
        final oldIndex = extras!['oldIndex'] as int;
        int newIndex = extras['newIndex'] as int;
        if (oldIndex < newIndex) newIndex--;
        final q = queue.value;
        final current = q[currentIndex];
        final item = q.removeAt(oldIndex);
        q.insert(newIndex, item);
        currentIndex = q.indexOf(current);
        queue.add(q);
        mediaItem.add(current);
        break;

      // ── Insert next in queue ────────────────────────────────────────────
      case 'addPlayNextItem':
        _prefetch.cancel();
        final song = extras!['mediaItem'] as MediaItem;
        final q = queue.value;
        q.insert(currentIndex + 1, song);
        queue.add(q);
        _queueMgr.onItemInsertedAfterCurrent(song.id);
        break;

      // ── User queue: "Add to queue" / "Play next" ────────────────────────
      // Both add to the USER SECTION, which always plays right after the
      // current song and ahead of the context/autoplay tail (and is exempt
      // from shuffle — see QueueManager). "Add to queue" appends to the end of
      // that section; "Play next" (playNext:true) inserts at its front.
      case 'addToUserQueue':
        _prefetch.cancel();
        final song = extras!['mediaItem'] as MediaItem;
        final playNext = extras['playNext'] == true;
        final q = queue.value;
        // If it's already pending in the user section, pull its stale copy so
        // the re-add moves it (matches QueueManager.onUserEnqueued's remove+add).
        if (_queueMgr.isUserQueued(song.id)) {
          final existing = q.indexWhere((m) => m.id == song.id);
          if (existing > currentIndex) q.removeAt(existing);
        }
        final pos = playNext
            ? (currentIndex + 1).clamp(0, q.length)
            : _queueMgr.userQueueInsertIndex(q, currentIndex);
        q.insert(pos, song);
        queue.add(q);
        _queueMgr.onUserEnqueued(song.id, front: playNext);
        break;

      // ── Clear all but current ───────────────────────────────────────────
      case 'clearQueue':
        _prefetch.cancel();
        if (currentIndex > 0 && currentIndex < queue.value.length) {
          await customAction('reorderQueue',
              {'oldIndex': currentIndex, 'newIndex': 0});
        }
        final q = queue.value;
        if (q.length > 1) {
          q.removeRange(1, q.length);
          queue.add(q);
        }
        if (q.isNotEmpty) {
          _queueMgr.onClearedExceptCurrent(q.first.id);
        }
        _queueMgr.resetUserQueue();
        break;

      // ── Dismiss the player entirely ─────────────────────────────────────
      // Stops playback and tears the whole session down: empties the queue and
      // nulls the current media item so the mini-player disappears and the
      // screen reclaims the space. Playback resumes only when the user starts
      // something new. (PlayerController also clears the saved session so this
      // survives a restart.)
      case 'dismissPlayer':
        // pause() not stop() — see playAllFrom for why stop() bleeds the last
        // position into the next track. clearForReload() empties the source so
        // playback is silenced while the player stays alive (resetting the
        // timeline to 0 when the user next plays something).
        await _engine.player.pause();
        await _engine.clearForReload();
        _engine.setPhase(PlaybackPhase.idle, reason: 'dismissPlayer');
        currentSongUrl = null;
        currentIndex = 0;
        queue.add([]);
        _queueMgr.resetUserQueue();
        mediaItem.add(null);
        playbackState.add(playbackState.value.copyWith(
          processingState: AudioProcessingState.idle,
          playing: false,
        ));
        break;

      // ── Toggle loudness normalisation ───────────────────────────────────
      case 'toggleLoudnessNormalization':
        // Disabling reapplies the USER's volume; it must not jump to 100%.
        _engine.setNormalizationEnabled(extras!['enable'] as bool);
        Hive.box('AppPrefs').put(
            'loudnessNormalization', _engine.loudnessNormalizationEnabled);
        break;

      // ── Toggle queue loop ───────────────────────────────────────────────
      case 'toggleQueueLoop':
        _queueMgr.queueLoopEnabled = extras!['enable'] as bool;
        Hive.box('AppPrefs').put('queueLoopMode', _queueMgr.queueLoopEnabled);
        break;

      // ── Set volume (0–100) ──────────────────────────────────────────────
      case 'setVolume':
        // Slider is 0..100; the engine folds in the normalization gain.
        _engine.setUserVolume((extras!['value'] as num).toDouble());
        break;

      // ── Set playback rate ───────────────────────────────────────────────
      // Added for Podcast Mode, which offers 0.75×–2× (music has no speed UI
      // and never sends this). Purely additive: with no caller the engine
      // stays at just_audio's 1.0 default, so music playback is unchanged.
      // The podcast player resets this to 1.0 whenever a non-podcast item
      // becomes current, so a fast episode can't leave music playing fast.
      case 'setSpeed':
        final rate = (extras!['value'] as num).toDouble().clamp(0.25, 3.0);
        await _engine.player.setSpeed(rate);
        break;

      // ── Reload current track at the newly-selected quality ──────────────
      // Re-resolves the current song's URL against the updated qualityPref and
      // swaps the source in place, restoring playback position so the switch
      // feels seamless. No-op when nothing is loaded.
      case 'reloadCurrentQuality':
        if (currentIndex < 0 || currentIndex >= queue.value.length) break;
        final item = queue.value[currentIndex];
        final reloadIndex = currentIndex;
        final wasPlaying = _engine.player.playing;
        final pos = _engine.player.position;

        await _engine.player.pause();
        await _engine.clearForReload();

        final streamInfo =
            await checkNGetUrl(item.id, generateNewUrl: true);

        // Guard: user may have skipped while we were fetching.
        if (reloadIndex != currentIndex) break;
        if (!streamInfo.playable || streamInfo.audio == null) {
          _engine.setPhase(PlaybackPhase.error,
              reason: 'reloadCurrentQuality unplayable');
          break;
        }

        _applyStreamExtras(item, streamInfo);
        currentSongUrl = item.extras!['url'] as String;
        await _engine.loadCurrent(_engine.createSource(item));
        await _engine.player.seek(pos);
        // Unconditional: the engine stores loudness even when normalization
        // is off, so toggling it mid-track applies the right gain at once.
        _engine.applyLoudness(streamInfo.audio!.loudnessDb);
        if (wasPlaying) await _engine.player.play();
        break;

      // ── Restore saved session on app start ─────────────────────────────
      case 'restoreSession':
        final items = extras!['items'] as List<MediaItem>;
        final restoreIndex = extras['index'] as int;
        final posMs = extras['positionMs'] as int? ?? 0;
        if (items.isEmpty) break;

        // Rebuild queue without playing yet
        queue.add(items);
        currentIndex = restoreIndex;
        // Restore the user section (ids still ahead of the restore point).
        final restoredUserIds =
            (extras['userQueue'] as List?)?.cast<String>() ?? const <String>[];
        _queueMgr.restoreUserQueue(restoredUserIds);
        _queueMgr.pruneConsumed(items, restoreIndex);
        mediaItem.add(items[restoreIndex]);

        _engine.setPhase(PlaybackPhase.loading,
            reason: 'restoreSession start');
        playbackState.add(playbackState.value.copyWith(
          processingState: AudioProcessingState.loading,
        ));

        final restoreStream = await checkNGetUrl(items[restoreIndex].id);
        if (!restoreStream.playable) {
          _engine.setPhase(PlaybackPhase.error,
              reason: 'restoreSession unplayable');
          break;
        }

        _applyStreamExtras(items[restoreIndex], restoreStream);
        currentSongUrl = items[restoreIndex].extras!['url'] as String;
        await _engine.clearForReload();
        await _engine.loadCurrent(_engine.createSource(items[restoreIndex]));
        _engine.setPhase(PlaybackPhase.ready,
            reason: 'restoreSession source ready');
        playbackState.add(playbackState.value.copyWith(
          queueIndex: restoreIndex,
          processingState: AudioProcessingState.ready,
        ));
        // Seek to saved position but don't auto-play — user resumes manually
        try {
          await _engine.player.seek(Duration(milliseconds: posMs));
        } catch (e) {
          logD('handler',
              'restoreSession seek failed (${e.runtimeType}) — retry handler will recover');
        }
        _prefetchNext();
        break;

      // ── Replace queue with given items and play from index ─────────────
      case 'playAllFrom':
        _prefetch.cancel();
        final rawItems = extras!['items'] as List;
        final items = rawItems.cast<MediaItem>();
        if (items.isEmpty) break;

        var startIndex = extras['startIndex'] as int? ?? 0;
        if (startIndex < 0 || startIndex >= items.length) {
          startIndex = 0;
        }

        // Set phase BEFORE teardown awaits (see playByIndex for rationale).
        _engine.setPhase(PlaybackPhase.loading,
            reason: 'playAllFrom start');

        // Reset queue state for ordered playback (clears shuffle, etc.)
        _queueMgr.reset();
        Hive.box('AppPrefs').put('shuffleMode', false);
        Get.find<PlayerController>().syncShuffleDisabled();

        // Pause (NOT stop) before clearing the source. stop() releases the
        // platform player and retains the last position; the subsequent
        // play() then resumes the NEW track from the OLD track's position
        // (or, if it overruns the shorter track, somewhere mid/ahead). pause()
        // keeps the player alive so clear()+add() resets the timeline to 0 —
        // the same pattern playByIndex/setSourceNPlay use without the bug.
        await _engine.player.pause();
        await _engine.clearForReload();

        queue.add(items);
        currentIndex = startIndex;
        var currentItem = items[startIndex];
        mediaItem.add(currentItem);
        playbackState.add(playbackState.value.copyWith(
          processingState: AudioProcessingState.loading,
          playing: false,
        ));

        var streamInfo = await checkNGetUrl(currentItem.id);

        // Same in-place repair as playByIndex: starting a playlist ON the dead
        // track must not be a dead end either.
        if (!streamInfo.playable &&
            TrackRematchService.shouldRematch(streamInfo.lastStatus)) {
          final repaired = await _repairUnplayable(currentItem);
          if (repaired != null) {
            currentItem = repaired.item;
            streamInfo = repaired.stream;
            final q = queue.value;
            if (currentIndex >= 0 && currentIndex < q.length) {
              q[currentIndex] = currentItem;
              queue.add(q);
            }
            mediaItem.add(currentItem);
          }
        }

        if (!streamInfo.playable) {
          currentSongUrl = null;
          _engine.setPhase(PlaybackPhase.error,
              reason: 'playAllFrom unplayable');
          unawaited(ErrorLogService.instance.recordPlaybackFailure(
            videoId: currentItem.id,
            route: streamInfo.clientId,
            step: streamInfo.lastStatus,
            retryCount: _retryTracker.attemptsFor(currentItem.id),
            detail: 'playAllFrom: ${streamInfo.statusMSG}',
          ));
          Get.find<PlayerController>().notifyError(streamInfo.statusMSG);
          playbackState.add(playbackState.value.copyWith(
            processingState: AudioProcessingState.error,
            errorMessage: streamInfo.statusMSG,
          ));
          break;
        }

        _applyStreamExtras(currentItem, streamInfo);
        currentSongUrl = currentItem.extras!['url'] as String;
        await _engine.loadCurrent(_engine.createSource(currentItem));

        _engine.setPhase(PlaybackPhase.ready,
            reason: 'playAllFrom source ready');
        playbackState.add(playbackState.value.copyWith(
          queueIndex: currentIndex,
          processingState: AudioProcessingState.ready,
        ));

        // Unconditional: the engine stores loudness even when normalization
        // is off, so toggling it mid-track applies the right gain at once.
        _engine.applyLoudness(streamInfo.audio!.loudnessDb);

        await _engine.player.play();
        _engine.setPhase(PlaybackPhase.playing,
            reason: 'playAllFrom playing');
        _prefetchNext();
        break;

      // ── Replace queue with shuffled items and play ─────────────────────
      case 'playShuffled':
        _prefetch.cancel();
        final rawShuffleItems = extras!['items'] as List;
        final shuffleItems = rawShuffleItems.cast<MediaItem>();
        if (shuffleItems.isEmpty) break;

        // Set phase BEFORE teardown awaits (see playByIndex for rationale).
        _engine.setPhase(PlaybackPhase.loading,
            reason: 'playShuffled start');

        // This is a one-shot shuffled queue; do not enable global shuffle mode.
        _queueMgr.reset();
        Hive.box('AppPrefs').put('shuffleMode', false);
        Get.find<PlayerController>().syncShuffleDisabled();

        // pause() not stop() — see playAllFrom for why stop() bleeds the
        // previous track's seek position into the new one.
        await _engine.player.pause();
        await _engine.clearForReload();

        queue.add(shuffleItems);
        currentIndex = 0;
        var firstItem = shuffleItems.first;
        mediaItem.add(firstItem);
        playbackState.add(playbackState.value.copyWith(
          processingState: AudioProcessingState.loading,
          playing: false,
        ));

        var shuffleStream = await checkNGetUrl(firstItem.id);

        // Same in-place repair as playByIndex / playAllFrom.
        if (!shuffleStream.playable &&
            TrackRematchService.shouldRematch(shuffleStream.lastStatus)) {
          final repaired = await _repairUnplayable(firstItem);
          if (repaired != null) {
            firstItem = repaired.item;
            shuffleStream = repaired.stream;
            final q = queue.value;
            if (q.isNotEmpty) {
              q[0] = firstItem;
              queue.add(q);
            }
            mediaItem.add(firstItem);
          }
        }

        if (!shuffleStream.playable) {
          currentSongUrl = null;
          _engine.setPhase(PlaybackPhase.error,
              reason: 'playShuffled unplayable');
          unawaited(ErrorLogService.instance.recordPlaybackFailure(
            videoId: firstItem.id,
            route: shuffleStream.clientId,
            step: shuffleStream.lastStatus,
            retryCount: _retryTracker.attemptsFor(firstItem.id),
            detail: 'playShuffled: ${shuffleStream.statusMSG}',
          ));
          Get.find<PlayerController>().notifyError(shuffleStream.statusMSG);
          playbackState.add(playbackState.value.copyWith(
            processingState: AudioProcessingState.error,
            errorMessage: shuffleStream.statusMSG,
          ));
          break;
        }

        _applyStreamExtras(firstItem, shuffleStream);
        currentSongUrl = firstItem.extras!['url'] as String;
        await _engine.loadCurrent(_engine.createSource(firstItem));

        _engine.setPhase(PlaybackPhase.ready,
            reason: 'playShuffled source ready');
        playbackState.add(playbackState.value.copyWith(
          queueIndex: currentIndex,
          processingState: AudioProcessingState.ready,
        ));

        // Unconditional: the engine stores loudness even when normalization
        // is off, so toggling it mid-track applies the right gain at once.
        _engine.applyLoudness(shuffleStream.audio!.loudnessDb);

        await _engine.player.play();
        _engine.setPhase(PlaybackPhase.playing,
            reason: 'playShuffled playing');
        _prefetchNext();
        break;

      // ── Dispose ─────────────────────────────────────────────────────────
      case 'dispose':
        await _playbackEventSub?.cancel();
    await _durationSub?.cancel();
    _playbackEventSub = null;
    _durationSub = null;
    await _proxyServer?.dispose();
    _proxyServer = null;
        await _engine.dispose();
        super.stop();
        break;

      default:
        break;
    }
  }
}
