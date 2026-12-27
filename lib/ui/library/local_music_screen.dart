// ui/library/local_music_screen.dart
//
// "On this device" local music browser backed by MediaStore.
// Shows an explanation screen before asking for READ_MEDIA_AUDIO, handles
// permission denied and empty libraries cleanly, and pages large collections
// so startup stays fast.

import 'package:flutter/material.dart';
import '../widgets/ember_loading_indicator.dart';
import 'package:get/get.dart';

import '../../controllers/player_controller.dart';
import '../../services/local_audio_service.dart';
import '../widgets/mini_player.dart';

enum _LocalPermState { checking, explain, denied, granted }

class LocalMusicScreen extends StatefulWidget {
  const LocalMusicScreen({
    super.key,
    this.initialTracks,
    this.initialGranted,
  });

  /// Test hooks so widget tests can verify states without platform channels.
  final List<LocalAudioTrack>? initialTracks;
  final bool? initialGranted;

  @override
  State<LocalMusicScreen> createState() => _LocalMusicScreenState();
}

class _LocalMusicScreenState extends State<LocalMusicScreen> {
  static const _pageSize = 100;

  _LocalPermState _permState = _LocalPermState.checking;
  final List<LocalAudioTrack> _tracks = <LocalAudioTrack>[];
  bool _loadingMore = false;
  bool _hasMore = true;

  @override
  void initState() {
    super.initState();
    if (widget.initialGranted == false) {
      _permState = _LocalPermState.denied;
      return;
    }
    if (widget.initialTracks != null) {
      _permState = _LocalPermState.granted;
      _tracks.addAll(widget.initialTracks!);
      _hasMore = false;
      return;
    }
    _checkPermission();
  }

  Future<void> _checkPermission() async {
    final granted = await LocalAudioService.hasPermission();
    if (!mounted) return;
    if (granted) {
      setState(() => _permState = _LocalPermState.granted);
      await _loadNextPage();
    } else {
      setState(() => _permState = _LocalPermState.explain);
    }
  }

  Future<void> _requestPermission() async {
    final granted = await LocalAudioService.requestPermission();
    if (!mounted) return;
    if (granted) {
      setState(() => _permState = _LocalPermState.granted);
      await _loadNextPage();
    } else {
      setState(() => _permState = _LocalPermState.denied);
    }
  }

  Future<void> _loadNextPage() async {
    if (_loadingMore || !_hasMore) return;
    setState(() => _loadingMore = true);
    try {
      final page = await LocalAudioService.fetchPage(
        offset: _tracks.length,
        limit: _pageSize,
      );
      if (!mounted) return;
      setState(() {
        _tracks.addAll(page);
        _hasMore = page.length == _pageSize;
      });
    } catch (_) {
      if (mounted) setState(() => _hasMore = false);
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    if (_permState == _LocalPermState.checking) {
      return Scaffold(
        backgroundColor: cs.surface,
        appBar: AppBar(title: const Text('On this device')),
        body: const Center(
            child: EmberLoadingIndicator(size: 48, contained: true)),
      );
    }

    if (_permState == _LocalPermState.explain) {
      return Scaffold(
        backgroundColor: cs.surface,
        appBar: AppBar(title: const Text('On this device')),
        body: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.folder_outlined, size: 56, color: cs.primary),
              const SizedBox(height: 16),
              Text(
                'Play music stored on this device',
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge?.copyWith(
                  color: cs.onSurface,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Ember needs audio library access to list your local songs, albums, and artists. Nothing is uploaded or tracked.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: cs.onSurfaceVariant),
              ),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _requestPermission,
                child: const Text('Allow access'),
              ),
            ],
          ),
        ),
      );
    }

    if (_permState == _LocalPermState.denied) {
      return Scaffold(
        backgroundColor: cs.surface,
        appBar: AppBar(title: const Text('On this device')),
        body: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.lock_outline_rounded,
                  size: 56, color: cs.onSurfaceVariant),
              const SizedBox(height: 16),
              Text(
                'Audio permission denied',
                style: theme.textTheme.titleLarge?.copyWith(
                  color: cs.onSurface,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Grant audio access in system settings or tap Retry to scan music stored on this phone.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: cs.onSurfaceVariant),
              ),
              const SizedBox(height: 20),
              FilledButton.tonal(
                onPressed: _requestPermission,
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }

    final albums = LocalAudioService.groupByAlbum(_tracks);
    final artists = LocalAudioService.groupByArtist(_tracks);

    return DefaultTabController(
      length: 3,
      child: Scaffold(
        backgroundColor: cs.surface,
        appBar: AppBar(
          title: const Text('On this device'),
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Songs'),
              Tab(text: 'Albums'),
              Tab(text: 'Artists'),
            ],
          ),
        ),
        body: () {
          final content = _tracks.isEmpty && !_loadingMore
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    'No local music files found on this device.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(color: cs.onSurfaceVariant),
                  ),
                ),
              )
            : TabBarView(
                children: [
                  NotificationListener<ScrollNotification>(
                    onNotification: (n) {
                      if (n.metrics.pixels >=
                          n.metrics.maxScrollExtent - 200) {
                        _loadNextPage();
                      }
                      return false;
                    },
                    child: ListView.builder(
                      itemCount: _tracks.length + (_hasMore ? 1 : 0),
                      itemBuilder: (_, i) {
                        if (i >= _tracks.length) {
                          return const Padding(
                            padding: EdgeInsets.all(16),
                            child: Center(
                                child: EmberLoadingIndicator(
                                    size: 36, contained: true)),
                          );
                        }
                        final t = _tracks[i];
                        return ListTile(
                          leading: Icon(Icons.music_note_rounded,
                              color: cs.primary),
                          title: Text(
                            t.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            '${t.artist} · ${t.album}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        );
                      },
                    ),
                  ),
                  ListView(
                    children: albums.entries
                        .map((e) => ListTile(
                              leading: const Icon(Icons.album_rounded),
                              title: Text(e.key,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis),
                              subtitle: Text('${e.value.length} tracks'),
                            ))
                        .toList(),
                  ),
                  ListView(
                    children: artists.entries
                        .map((e) => ListTile(
                              leading: const Icon(Icons.person_rounded),
                              title: Text(e.key,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis),
                              subtitle: Text('${e.value.length} tracks'),
                            ))
                        .toList(),
                  ),
                ],
              );
          return Get.isRegistered<PlayerController>()
              ? ScreenWithMiniPlayer(reserveSpace: true, child: content)
              : content;
        }(),
      ),
    );
  }
}
