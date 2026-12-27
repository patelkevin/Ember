// ui/home/yt_playlist_detail_screen.dart
//
// Opens a YouTube Music playlist card from the home feed, resolving its
// tracks via YtMusicService.fetchPlaylist with loading / error / retry states.

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import '../widgets/ember_loading_indicator.dart';
import 'package:get/get.dart';

import '../../controllers/player_controller.dart';
import '../../services/thumb_util.dart';
import '../../services/yt_music_service.dart';
import '../app_theme.dart';
import '../ui_helpers.dart';
import '../widgets/common_widgets.dart';
import '../widgets/mini_player.dart';
import '../widgets/track_actions.dart';

class YtPlaylistDetailScreen extends StatefulWidget {
  final String playlistId;
  final String title;
  final String thumbnail;

  const YtPlaylistDetailScreen({
    super.key,
    required this.playlistId,
    required this.title,
    required this.thumbnail,
  });

  @override
  State<YtPlaylistDetailScreen> createState() => _YtPlaylistDetailScreenState();
}

class _YtPlaylistDetailScreenState extends State<YtPlaylistDetailScreen> {
  final _pc = Get.find<PlayerController>();
  YtMusicPlaylist? _playlist;
  bool _loading = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    final pl = await YtMusicService.playlist(widget.playlistId);
    if (!mounted) return;
    setState(() {
      _playlist = pl;
      _loading = false;
      _failed = pl == null || pl.tracks.isEmpty;
    });
  }

  List<MediaItem> _toMediaItems(List<YtMusicSong> tracks) => tracks
      .map((s) => MediaItem(
            id: s.videoId,
            title: s.title,
            artist: s.artists.join(', '),
            album: s.album,
            artUri: Uri.tryParse(sizedThumb(s.thumbnail, ThumbnailSize.art)),
            extras: {
              if (s.thumbnail.isNotEmpty) 'thumbnail': s.thumbnail,
            },
          ))
      .toList();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final title = _playlist?.title.isNotEmpty == true
        ? _playlist!.title
        : widget.title;
    final cover = _playlist?.thumbnail.isNotEmpty == true
        ? _playlist!.thumbnail
        : widget.thumbnail;
    final tracks = _playlist?.tracks ?? const <YtMusicSong>[];

    return Scaffold(
      backgroundColor: cs.surface,
      body: ScreenWithMiniPlayer(
        reserveSpace: true,
        child: CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            backgroundColor: cs.surface,
            surfaceTintColor: Colors.transparent,
            leading: Center(
              child: IconButton.filledTonal(
                tooltip: 'Back',
                style: IconButton.styleFrom(
                  minimumSize: const Size(44, 44),
                  backgroundColor: Colors.black.withValues(alpha: 0.72),
                  foregroundColor: Colors.white,
                  shape: const CircleBorder(),
                ),
                icon: const Icon(Icons.arrow_back_rounded, size: 22),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
            title: Text(
              prettyTitle(title),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.screenMargin,
                8,
                AppSpacing.screenMargin,
                20,
              ),
              child: Column(
                children: [
                  Center(
                    child: ArtImage(
                      url: sizedThumb(cover, ThumbnailSize.art),
                      size: 200,
                      radius: AppRadius.xl,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    prettyTitle(title),
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: cs.onSurface,
                    ),
                  ),
                  if (tracks.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      '${tracks.length} songs',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                              minimumSize: const Size.fromHeight(48),
                              backgroundColor: cs.secondary,
                              foregroundColor: cs.onSecondary,
                            ),
                            onPressed: () => _pc.playAllMedia(
                              _toMediaItems(tracks),
                              startIndex: 0,
                            ),
                            icon: const Icon(Icons.play_arrow_rounded),
                            label: const Text('Play'),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: FilledButton.tonalIcon(
                            style: FilledButton.styleFrom(
                              minimumSize: const Size.fromHeight(48),
                              backgroundColor: cs.surfaceContainerHigh,
                              foregroundColor: cs.onSurface,
                            ),
                            onPressed: () {
                              final shuffled = List<YtMusicSong>.from(tracks)
                                ..shuffle();
                              _pc.playAllMedia(
                                _toMediaItems(shuffled),
                                startIndex: 0,
                              );
                            },
                            icon: const Icon(Icons.shuffle_rounded),
                            label: const Text('Shuffle'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (_loading)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                  child: EmberLoadingIndicator(size: 48, contained: true)),
            )
          else if (_failed)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Could not load playlist',
                      style: theme.textTheme.bodyLarge?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 12),
                    FilledButton.tonal(
                      onPressed: _load,
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            )
          else
            SliverList(
              delegate: SliverChildBuilderDelegate(
                (context, i) {
                  final s = tracks[i];
                  final artist = s.artists.join(', ');
                  return ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.screenMargin,
                      vertical: 2,
                    ),
                    leading: ArtImage(
                      url: sizedThumb(s.thumbnail, ThumbnailSize.tile),
                      size: 48,
                      radius: AppRadius.sm,
                    ),
                    title: Text(
                      prettyTitle(s.title),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      prettyTitle(artist),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: IconButton(
                      tooltip: 'Track options',
                      icon: Icon(Icons.more_vert_rounded,
                          color: cs.onSurfaceVariant, size: 20),
                      onPressed: () => showTrackActionsSheet(
                        context,
                        videoId: s.videoId,
                        title: s.title,
                        artist: artist,
                        thumbnail: s.thumbnail,
                      ),
                    ),
                    onTap: () => _pc.playAllMedia(
                      _toMediaItems(tracks),
                      startIndex: i,
                    ),
                  );
                },
                childCount: tracks.length,
              ),
            ),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 16,
            ),
          ),
        ],
      ),
      ),
    );
  }
}
