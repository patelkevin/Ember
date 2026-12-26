// ui/library/library_screen.dart
//
// Library tab + Liked Songs and Playlist detail screens. All data comes from
// the existing LibraryService (Hive-backed liked songs + local playlists) and
// playback is delegated to PlayerController.playAllMedia. No mock data.

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../../controllers/download_controller.dart';
import '../../controllers/import_controller.dart';
import '../../controllers/player_controller.dart';
import '../../controllers/playlist_download_controller.dart';
import '../../services/library_service.dart';
import '../../services/thumb_util.dart';
import '../../services/yt_auth_service.dart';
import '../../services/yt_music_service.dart';
import '../app_theme.dart';
import '../theme/motion.dart';
import '../shell/responsive.dart';
import '../ui_helpers.dart';
import '../widgets/common_widgets.dart';
import '../widgets/mini_player.dart';
import '../widgets/track_actions.dart';
import '../home/yt_playlist_detail_screen.dart';
import '../widgets/account_sheet.dart';
import 'import_playlist.dart';
import 'local_music_screen.dart';

part 'library_liked_songs.dart';
part 'library_playlist_detail.dart';
part 'library_downloads_screen.dart';


class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key});

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  final _import = Get.find<ImportController>();
  Worker? _jobsWorker;
  Worker? _authWorker;
  List<YtMusicPlaylist> _ytPlaylists = const [];
  bool _loadingYtPlaylists = false;
  bool _ytLoadFailed = false;
  bool _gridMode = true;

  void _refresh() => setState(() {});

  void _shuffleLibrary() {
    final seen = <String>{};
    final pool = <LibraryTrack>[];
    for (final t in LibraryService.getLiked()) {
      if (seen.add(t.videoId)) pool.add(t);
    }
    for (final pl in LibraryService.getPlaylists()) {
      for (final t in pl.tracks) {
        if (seen.add(t.videoId)) pool.add(t);
      }
    }
    if (pool.isEmpty) {
      Get.snackbar(
        'Library',
        'Like or add songs to shuffle your library',
        snackPosition: SnackPosition.BOTTOM,
      );
      return;
    }
    Get.find<PlayerController>()
        .playShuffledMedia(pool.map((t) => t.toMediaItem()).toList());
  }

  Future<void> _loadYtPlaylists() async {
    if (!YtAuthService.instance.isSignedIn.value) {
      if (mounted && (_ytPlaylists.isNotEmpty || _ytLoadFailed)) {
        setState(() {
          _ytPlaylists = const [];
          _ytLoadFailed = false;
        });
      }
      return;
    }
    if (_loadingYtPlaylists) return;
    if (mounted) {
      setState(() {
        _loadingYtPlaylists = true;
        _ytLoadFailed = false;
      });
    }
    final res = await YtMusicService.fetchUserPlaylists();
    if (!mounted) return;
    setState(() {
      _loadingYtPlaylists = false;
      if (res != null) {
        _ytPlaylists = res;
        _ytLoadFailed = false;
      } else {
        _ytLoadFailed = true;
      }
    });
  }

  @override
  void initState() {
    super.initState();
    // Rebuild (coarsely) when an import is added / removed / fails, so its
    // placeholder tile appears or disappears. Per-tile progress updates ride
    // on the tile's own Obx, so this doesn't fire every animation frame.
    _jobsWorker = ever(_import.jobs, (_) {
      if (mounted) setState(() {});
    });
    _authWorker = ever(YtAuthService.instance.isSignedIn, (_) {
      _loadYtPlaylists();
    });
    if (YtAuthService.instance.isSignedIn.value) {
      _loadYtPlaylists();
    }
  }

  @override
  void dispose() {
    _jobsWorker?.dispose();
    _authWorker?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Rebuild whenever the library box changes (e.g. a playlist created from
    // the Now Playing sheet) — this tab stays mounted, so without this it
    // would show stale data until manually refreshed.
    return ValueListenableBuilder(
      valueListenable: Hive.box('LibraryBox').listenable(),
      builder: (context, _, __) => _buildContent(context),
    );
  }

  Widget _buildContent(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final liked = LibraryService.getLiked();
    final playlists = LibraryService.getPlaylists();
    final jobs = _import.jobs.toList();

    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
    final scroll = CustomScrollView(
      slivers: [
        SliverAppBar(
          pinned: true,
          toolbarHeight: 72,
          backgroundColor: cs.surfaceContainerLow,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
          automaticallyImplyLeading: false,
          titleSpacing: AppSpacing.screenMargin,
          title: Text('Library',
              style: theme.textTheme.headlineLarge?.copyWith(
                fontWeight: FontWeight.w800,
                color: cs.onSurface,
                letterSpacing: -0.5,
              )),
          actions: const [
            HeaderHistoryButton(),
            SizedBox(width: 2),
            Padding(
              padding: EdgeInsets.only(right: AppSpacing.screenMargin - 4),
              child: AccountAvatarButton(),
            ),
          ],
        ),
        // ── Quick actions / View toggle toolbar ─────────────────────────
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.screenMargin,
              12,
              AppSpacing.screenMargin,
              18,
            ),
            child: Row(
              children: [
                Material(
                  color: cs.primaryContainer.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(20),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: _shuffleLibrary,
                    child: SizedBox(
                      height: 40,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.shuffle_rounded,
                              size: 18,
                              color: cs.primary,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'Shuffle',
                              style: theme.textTheme.labelLarge?.copyWith(
                                color: cs.primary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Material(
                  color: cs.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(20),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => showImportPlaylistSheet(context),
                    child: SizedBox(
                      height: 40,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.playlist_add_rounded,
                              size: 19,
                              color: cs.onSurface,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'Import',
                              style: theme.textTheme.labelLarge?.copyWith(
                                color: cs.onSurface,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const Spacer(),
                // Split M3 Expressive List / Grid toggle
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _ViewToggleSegment(
                      icon: Icons.format_list_bulleted_rounded,
                      tooltip: 'List view',
                      selected: !_gridMode,
                      isLeft: true,
                      onTap: () => setState(() => _gridMode = false),
                    ),
                    const SizedBox(width: 3),
                    _ViewToggleSegment(
                      icon: Icons.grid_view_rounded,
                      tooltip: 'Grid view',
                      selected: _gridMode,
                      isLeft: false,
                      onTap: () => setState(() => _gridMode = true),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        // ── Muted M3 smart collection tiles (Grid or List) ──────────────
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.screenMargin,
              0,
              AppSpacing.screenMargin,
              12,
            ),
            child: _gridMode
                ? GridView.count(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    padding: EdgeInsets.zero,
                    crossAxisCount: 3,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                    childAspectRatio: 0.72,
                    children: [
                      _SmartGridTile(
                        icon: Icons.favorite_border_rounded,
                        iconColor: const Color(0xFFDDBCE0),
                        colors: const [
                          Color(0xFF3F2844),
                          Color(0xFF281B2C),
                        ],
                        title: 'Liked',
                        subtitle: Obx(() {
                          final yt = YtAuthService.instance.isSignedIn.value;
                          return Text(
                            yt
                                ? 'Favorite songs'
                                : '${liked.length} ${liked.length == 1 ? 'song' : 'songs'}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall
                                ?.copyWith(color: cs.onSurfaceVariant),
                          );
                        }),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const LikedSongsScreen(),
                          ),
                        ),
                      ),
                      _SmartGridTile(
                        icon: Icons.download_rounded,
                        iconColor: const Color(0xFFAAC7FF),
                        colors: const [
                          Color(0xFF243E63),
                          Color(0xFF17273D),
                        ],
                        title: 'Downloaded',
                        subtitle: Obx(() {
                          final n =
                              Get.find<DownloadController>().downloads.length;
                          return Text(
                            n == 0 ? 'Offline songs' : '$n offline',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall
                                ?.copyWith(color: cs.onSurfaceVariant),
                          );
                        }),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const DownloadsScreen(),
                          ),
                        ),
                      ),
                      _SmartGridTile(
                        icon: Icons.folder_outlined,
                        iconColor: const Color(0xFFBEC6DC),
                        colors: const [
                          Color(0xFF2E3543),
                          Color(0xFF1D222B),
                        ],
                        title: 'On device',
                        subtitle: Text(
                          'Local songs',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall
                              ?.copyWith(color: cs.onSurfaceVariant),
                        ),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const LocalMusicScreen(),
                          ),
                        ),
                      ),
                    ],
                  )
                : Column(
                    children: [
                      _SmartListRow(
                        icon: Icons.favorite_border_rounded,
                        iconColor: const Color(0xFFDDBCE0),
                        colors: const [Color(0xFF3F2844), Color(0xFF281B2C)],
                        title: 'Liked',
                        subtitle: 'Favorite songs',
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const LikedSongsScreen(),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      _SmartListRow(
                        icon: Icons.download_rounded,
                        iconColor: const Color(0xFFAAC7FF),
                        colors: const [Color(0xFF243E63), Color(0xFF17273D)],
                        title: 'Downloaded',
                        subtitle: 'Offline songs',
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const DownloadsScreen(),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      _SmartListRow(
                        icon: Icons.folder_outlined,
                        iconColor: const Color(0xFFBEC6DC),
                        colors: const [Color(0xFF2E3543), Color(0xFF1D222B)],
                        title: 'On device',
                        subtitle: 'Local songs',
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const LocalMusicScreen(),
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
        ),
        // ── Playlists grid (shown when user has playlists or imports) ───
        if (playlists.isNotEmpty || jobs.isNotEmpty) ...[
          SliverPadding(
            padding: const EdgeInsets.only(top: AppSpacing.section - 8),
            sliver: SliverToBoxAdapter(
              child: SectionHeader(
                title: 'Playlists',
                action: _SmallPill(
                  label: 'Import',
                  onTap: () => showImportPlaylistSheet(context),
                ),
              ),
            ),
          ),
          SliverPadding(
            padding:
                const EdgeInsets.symmetric(horizontal: AppSpacing.screenMargin),
            sliver: Builder(builder: (context) {
              final cols = gridColumns(MediaQuery.sizeOf(context).width);
              return SliverGrid(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: cols,
                  crossAxisSpacing: AppSpacing.rowGap,
                  mainAxisSpacing: AppSpacing.section - 8,
                  // Square cover + 10 gap + two text lines (scaled).
                  mainAxisExtent: (MediaQuery.sizeOf(context).width -
                              AppSpacing.screenMargin * 2 -
                              AppSpacing.rowGap * (cols - 1)) /
                          cols +
                      16 +
                      44 * MediaQuery.textScalerOf(context).scale(1),
                ),
                delegate: SliverChildBuilderDelegate(
                  (_, i) {
                    // In-progress imports render first as placeholder tiles, then
                    // the real playlists.
                    if (i < jobs.length) {
                      return _ImportingTile(job: jobs[i]);
                    }
                    final pl = playlists[i - jobs.length];
                    return _PlaylistTile(
                      playlist: pl,
                      onTap: () async {
                        await Navigator.of(context).push(MaterialPageRoute(
                            builder: (_) =>
                                PlaylistDetailScreen(playlistId: pl.id)));
                        if (mounted) _refresh();
                      },
                    );
                  },
                  childCount: jobs.length + playlists.length,
                ),
              );
            }),
          ),
        ],
        // ── Account playlists (pull-to-refresh to reload) ───────────────
        if (YtAuthService.instance.isSignedIn.value) ...[
          const SliverToBoxAdapter(child: SizedBox(height: 16)),
          if (_loadingYtPlaylists && _ytPlaylists.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 28),
                child: Center(
                  child: SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      color: cs.primary,
                    ),
                  ),
                ),
              ),
            )
          else if (_ytPlaylists.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.screenMargin,
                  vertical: 12,
                ),
                child: Text(
                  _ytLoadFailed
                      ? 'Could not load playlists. Pull down to retry.'
                      : 'No playlists found on this account.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.screenMargin),
              sliver: Builder(builder: (context) {
                final cols = gridColumns(MediaQuery.sizeOf(context).width);
                return SliverGrid(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: cols,
                    crossAxisSpacing: AppSpacing.rowGap,
                    mainAxisSpacing: AppSpacing.section - 8,
                    mainAxisExtent: (MediaQuery.sizeOf(context).width -
                                AppSpacing.screenMargin * 2 -
                                AppSpacing.rowGap * (cols - 1)) /
                            cols +
                        16 +
                        44 * MediaQuery.textScalerOf(context).scale(1),
                  ),
                  delegate: SliverChildBuilderDelegate(
                    (_, i) {
                      final pl = _ytPlaylists[i];
                      return _YtPlaylistTile(
                        playlist: pl,
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => YtPlaylistDetailScreen(
                              playlistId: pl.playlistId,
                              title: pl.title,
                              thumbnail: pl.thumbnail,
                            ),
                          ),
                        ),
                      );
                    },
                    childCount: _ytPlaylists.length,
                  ),
                );
              }),
            ),
        ],
        SliverToBoxAdapter(child: SizedBox(height: bottomDockInset(context) + 72)),
      ],
    );
    return Stack(
      children: [
        RefreshIndicator(
          color: cs.primary,
          backgroundColor: cs.surfaceContainerHigh,
          onRefresh: _loadYtPlaylists,
          child: scroll,
        ),
        Positioned(
          right: AppSpacing.screenMargin,
          bottom: bottomInset + 150,
          child: Material(
            color: cs.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(28),
            elevation: 4,
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => _createPlaylist(context),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.add_rounded, size: 20, color: cs.onSurface),
                    const SizedBox(width: 8),
                    Text(
                      'New playlist',
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: cs.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _createPlaylist(BuildContext context) async {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: cs.surfaceContainerHigh,
        title: Text('New playlist',
            style: theme.textTheme.titleLarge?.copyWith(color: cs.onSurface)),
        content: TextField(
          controller: controller,
          autofocus: true,
          style: theme.textTheme.bodyLarge?.copyWith(color: cs.onSurface),
          decoration: const InputDecoration(hintText: 'Playlist name'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          TextButton(
              onPressed: () => Navigator.pop(context, controller.text.trim()),
              child: const Text('Create')),
        ],
      ),
    );
    controller.dispose();
    if (name != null && name.isNotEmpty) {
      LibraryService.createPlaylist(name);
      _refresh();
    }
  }
}

/// Placeholder tile for an in-progress (or failed) playlist import. Shows a
/// progress ring as the cover while importing; on failure becomes a tap-to-
/// retry tile with a dismiss button. Replaced by a real ArtCard once the
/// import resolves and saves a LocalPlaylist.
class _ImportingTile extends StatelessWidget {
  final ImportJob job;
  const _ImportingTile({required this.job});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Obx(() {
      final failed = job.failed.value;
      final progress = job.progress.value;
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: failed ? () => Get.find<ImportController>().retry(job) : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            AspectRatio(
              aspectRatio: 1,
              child: Container(
                decoration: BoxDecoration(
                  color: cs.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                ),
                clipBehavior: Clip.antiAlias,
                child: Stack(
                  children: [
                    Center(
                      child: failed
                          ? Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.refresh_rounded,
                                    color: cs.onSurfaceVariant, size: 34),
                                const SizedBox(height: 8),
                                Text('Tap to retry',
                                    style: theme.textTheme.labelSmall?.copyWith(
                                        color: cs.onSurfaceVariant)),
                              ],
                            )
                          : Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SizedBox(
                                  width: 46,
                                  height: 46,
                                  child: CircularProgressIndicator(
                                    value: progress <= 0 ? null : progress,
                                    strokeWidth: 3,
                                    color: cs.primary,
                                    backgroundColor: cs.surfaceContainerHighest,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Text('${(progress * 100).round()}%',
                                    style: theme.textTheme.labelSmall?.copyWith(
                                        color: cs.onSurfaceVariant)),
                              ],
                            ),
                    ),
                    if (failed)
                      Positioned(
                        top: 6,
                        right: 6,
                        child: GestureDetector(
                          onTap: () =>
                              Get.find<ImportController>().dismiss(job),
                          child: Container(
                            padding: const EdgeInsets.all(4),
                            decoration: const BoxDecoration(
                              color: Colors.black54,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Icons.close_rounded,
                                size: 16, color: Colors.white),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text(prettyTitle(job.name),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall?.copyWith(
                    color: cs.onSurface, fontWeight: FontWeight.w600)),
            const SizedBox(height: 2),
            Text(failed ? 'Import failed' : 'Importing…',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                    color: failed ? cs.error : cs.primary)),
          ],
        ),
      );
    });
  }
}

/// Playlist-detail app-bar action: download / downloading / downloaded.
/// Tapping starts a background download (or removes the offline copy when
/// already downloaded). Never blocks playback.
class _PlaylistDownloadAction extends StatelessWidget {
  final LocalPlaylist playlist;
  const _PlaylistDownloadAction({required this.playlist});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final c = Get.find<PlaylistDownloadController>();
    return Obx(() {
      if (c.isDownloading(playlist.id)) {
        final p = c.progressFor(playlist.id);
        return Padding(
          padding: const EdgeInsets.all(14),
          child: SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(
              value: p <= 0 ? null : p,
              strokeWidth: 2,
              color: cs.primary,
              backgroundColor: cs.surfaceContainerHighest,
            ),
          ),
        );
      }
      final downloaded = c.isDownloaded(playlist.id);
      return IconButton(
        tooltip: downloaded ? 'Playlist downloaded' : 'Download playlist',
        icon: Icon(
          downloaded ? Icons.download_done_rounded : Icons.download_rounded,
          color: downloaded ? cs.primary : cs.onSurface,
        ),
        onPressed: () {
          if (downloaded) {
            c.removeDownload(playlist);
            Get.snackbar('Removed download',
                'Offline copy of “${playlist.name}” deleted',
                snackPosition: SnackPosition.BOTTOM,
                backgroundColor: cs.surfaceContainerHigh,
                colorText: cs.onSurface,
                duration: const Duration(seconds: 2));
          } else {
            c.download(playlist);
            Get.snackbar('Downloading playlist',
                '“${playlist.name}” is downloading in the background',
                snackPosition: SnackPosition.BOTTOM,
                backgroundColor: cs.surfaceContainerHigh,
                colorText: cs.onSurface,
                duration: const Duration(seconds: 3));
          }
        },
      );
    });
  }
}

/// A quiet 36px text pill used as a section action ("Import").
class _SmallPill extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  const _SmallPill({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return FilledButton.tonal(
      onPressed: onTap,
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 36),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        visualDensity: VisualDensity.compact,
        shape: const StadiumBorder(),
      ),
      child: Text(label),
    );
  }
}

/// A playlist in the Library grid: a mosaic cover, its name, and either the
/// song count or (in tertiary) its offline-download state.
class _PlaylistTile extends StatelessWidget {
  final LocalPlaylist playlist;
  final VoidCallback onTap;
  const _PlaylistTile({required this.playlist, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final dl = Get.find<PlaylistDownloadController>();
    final count = playlist.tracks.length;
    return Pressable(
      pressedScale: 0.97,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 1,
            child: PlaylistMosaic(playlist: playlist),
          ),
          const SizedBox(height: 10),
          Text(prettyTitle(playlist.name),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyLarge?.copyWith(
                color: cs.onSurface,
                fontWeight: FontWeight.w500,
              )),
          const SizedBox(height: 2),
          Obx(() {
            if (dl.isDownloading(playlist.id)) {
              final p = (dl.progressFor(playlist.id) * 100).round();
              return Text('Downloading $p%',
                  maxLines: 1,
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(color: cs.tertiary));
            }
            final songs = '$count ${count == 1 ? 'song' : 'songs'}';
            return Text(
                dl.isDownloaded(playlist.id) ? '$songs · offline' : songs,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                    color: dl.isDownloaded(playlist.id)
                        ? cs.tertiary
                        : cs.onSurfaceVariant));
          }),
        ],
      ),
    );
  }
}

/// A playlist cover: a 2×2 grid of its first four distinct artworks, or the
/// first artwork alone when it has fewer than four.
class PlaylistMosaic extends StatelessWidget {
  final LocalPlaylist playlist;
  final double radius;
  const PlaylistMosaic(
      {super.key, required this.playlist, this.radius = AppRadius.sm});

  @override
  Widget build(BuildContext context) {
    final firstArt = playlist.tracks
        .map((t) => t.thumbnail)
        .firstWhere((u) => u.isNotEmpty, orElse: () => playlist.thumbnailUrl);
    return AspectRatio(
      aspectRatio: 1,
      child: LayoutBuilder(builder: (context, c) {
        return ArtImage(
          url: sizedThumb(firstArt, ThumbnailSize.card),
          size: c.maxWidth,
          radius: radius,
        );
      }),
    );
  }
}

class _ViewToggleSegment extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final bool selected;
  final bool isLeft;
  final VoidCallback onTap;

  const _ViewToggleSegment({
    required this.icon,
    required this.tooltip,
    required this.selected,
    required this.isLeft,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final radius = isLeft
        ? const BorderRadius.horizontal(
            left: Radius.circular(20),
            right: Radius.circular(8),
          )
        : const BorderRadius.horizontal(
            left: Radius.circular(8),
            right: Radius.circular(20),
          );
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        color: selected ? cs.secondary : cs.surfaceContainerLow,
        borderRadius: radius,
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: Tooltip(
            message: tooltip,
            child: SizedBox(
              width: 44,
              height: 40,
              child: Icon(
                icon,
                size: 20,
                color: selected ? cs.onSecondary : cs.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SmartListRow extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final List<Color> colors;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _SmartListRow({
    required this.icon,
    required this.iconColor,
    required this.colors,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Material(
      color: cs.surfaceContainerLow,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: colors,
                  ),
                ),
                child: Icon(icon, size: 24, color: iconColor),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: cs.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      subtitle,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: cs.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}

class _SmartGridTile extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final List<Color> colors;
  final String title;
  final Widget subtitle;
  final VoidCallback onTap;

  const _SmartGridTile({
    required this.icon,
    required this.iconColor,
    required this.colors,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Pressable(
      pressedScale: 0.96,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 1,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: colors,
                ),
              ),
              child: Center(
                child: Icon(icon, size: 38, color: iconColor),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleSmall?.copyWith(
              color: cs.onSurface,
              fontWeight: FontWeight.w700,
            ),
          ),
          subtitle,
        ],
      ),
    );
  }
}

class _YtPlaylistTile extends StatelessWidget {
  final YtMusicPlaylist playlist;
  final VoidCallback onTap;

  const _YtPlaylistTile({required this.playlist, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final thumb = sizedThumb(playlist.thumbnail, ThumbnailSize.card);
    return Pressable(
      pressedScale: 0.97,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 1,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: thumb.isNotEmpty
                  ? CachedNetworkImage(
                      imageUrl: thumb,
                      fit: BoxFit.cover,
                      memCacheWidth: 420,
                      memCacheHeight: 420,
                      errorWidget: (_, __, ___) => _fallback(cs),
                    )
                  : _fallback(cs),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            playlist.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleSmall?.copyWith(
              color: cs.onSurface,
              fontWeight: FontWeight.w700,
            ),
          ),
          Text(
            'Playlist',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              color: cs.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _fallback(ColorScheme cs) => Container(
        color: cs.surfaceContainerHigh,
        child: Icon(
          Icons.queue_music_rounded,
          size: 38,
          color: cs.onSurfaceVariant,
        ),
      );
}

