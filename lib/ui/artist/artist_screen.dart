// ui/artist/artist_screen.dart
//
// Material 3 Expressive Artist page matching the Stitch "Ember" Artist layout,
// backed by real YouTube Music artist data (portrait hero, subscriber count,
// monthly audience, true latest release sorted by year, and top songs shelf).

import 'package:audio_service/audio_service.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../widgets/ember_loading_indicator.dart';
import 'package:get/get.dart';
import 'package:hive/hive.dart';

import '../../controllers/player_controller.dart';
import '../../services/album_service.dart';
import '../../services/artist_service.dart';
import '../../services/thumb_util.dart';
import '../../services/yt_auth_service.dart';
import '../../services/yt_music_service.dart';
import '../search/album_detail_screen.dart';
import '../ui_helpers.dart';
import '../widgets/mini_player.dart';
import '../widgets/track_actions.dart';

class ArtistScreen extends StatefulWidget {
  final String name;
  final String? heroImageUrl;
  final String? subtitle;
  final List<MediaItem> tracks;

  const ArtistScreen({
    super.key,
    required this.name,
    this.heroImageUrl,
    this.subtitle,
    this.tracks = const [],
  });

  @override
  State<ArtistScreen> createState() => _ArtistScreenState();
}

class _ArtistScreenState extends State<ArtistScreen> {
  static const _subsKey = 'subscribedArtists';

  ArtistPageData? _page;
  late List<MediaItem> _tracks;
  bool _loading = false;
  bool _subscribed = false;

  @override
  void initState() {
    super.initState();
    _tracks = List<MediaItem>.of(widget.tracks);
    _loadSubscribed();
    final cached = ArtistService.peekCached(widget.name);
    if (cached != null) {
      _page = cached;
      if (_tracks.isEmpty) _tracks = cached.topSongs;
      if (YtAuthService.instance.isSignedIn.value && cached.channelId != null) {
        _subscribed = cached.subscribed;
      }
      return;
    }
    if (widget.name.trim().isNotEmpty && _tracks.isEmpty) {
      _fetchArtistData();
    }
  }

  void _loadSubscribed() {
    if (!Hive.isBoxOpen('AppPrefs')) return;
    final list =
        (Hive.box('AppPrefs').get(_subsKey) as List?)?.cast<String>() ?? const [];
    _subscribed = list.contains(widget.name.trim().toLowerCase());
  }

  Future<void> _toggleSubscribe() async {
    final key = widget.name.trim().toLowerCase();
    final next = !_subscribed;
    setState(() => _subscribed = next);

    // Sync with YouTube Music account when signed in and channelId is known.
    final cid = _page?.channelId;
    if (YtAuthService.instance.isSignedIn.value && cid != null && cid.isNotEmpty) {
      final ok = await ArtistService.toggleSubscribe(cid, subscribe: next);
      if (!ok && mounted) {
        setState(() => _subscribed = !next);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not update subscription')),
        );
        return;
      }
    }

    if (!Hive.isBoxOpen('AppPrefs')) return;
    final box = Hive.box('AppPrefs');
    final list = ((box.get(_subsKey) as List?)?.cast<String>() ?? const [])
        .toSet();
    if (next) {
      list.add(key);
    } else {
      list.remove(key);
    }
    box.put(_subsKey, list.toList());
  }

  Future<void> _fetchArtistData() async {
    setState(() => _loading = true);
    try {
      final page = await ArtistService.fetchArtist(
        widget.name,
        onPartial: (partial) {
          if (!mounted) return;
          setState(() {
            _page = partial;
            _tracks = partial.topSongs;
            if (YtAuthService.instance.isSignedIn.value &&
                partial.channelId != null) {
              _subscribed = partial.subscribed;
            }
            _loading = false;
          });
        },
      );
      if (!mounted) return;
      if (page != null) {
        setState(() {
          _page = page;
          _tracks = page.topSongs;
          if (YtAuthService.instance.isSignedIn.value &&
              page.channelId != null) {
            _subscribed = page.subscribed;
          }
          _loading = false;
        });
        // If the artist page itself had no top songs shelf, fall back quietly.
        if (page.topSongs.isEmpty) {
          final results = await YtMusicService.searchSongs(widget.name);
          if (!mounted) return;
          setState(() {
            _tracks = results
                .map(
                  (s) => MediaItem(
                    id: s.videoId,
                    title: s.title,
                    artist: s.artists.join(', '),
                    album: s.album,
                    artUri: s.thumbnail.isEmpty
                        ? null
                        : Uri.tryParse(
                            sizedThumb(s.thumbnail, ThumbnailSize.art),
                          ),
                    extras: {
                      if (s.thumbnail.isNotEmpty) 'thumbnail': s.thumbnail,
                    },
                  ),
                )
                .toList();
          });
        }
        return;
      }

      // Fallback when artist browse lookup is unavailable.
      final results = await YtMusicService.searchSongs(widget.name);
      if (!mounted) return;
      setState(() {
        _tracks = results
            .map(
              (s) => MediaItem(
                id: s.videoId,
                title: s.title,
                artist: s.artists.join(', '),
                album: s.album,
                artUri: s.thumbnail.isEmpty
                    ? null
                    : Uri.tryParse(sizedThumb(s.thumbnail, ThumbnailSize.art)),
                extras: {if (s.thumbnail.isNotEmpty) 'thumbnail': s.thumbnail},
              ),
            )
            .toList();
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final pc = Get.isRegistered<PlayerController>()
        ? Get.find<PlayerController>()
        : null;

    final displayName = _page?.name ?? widget.name;
    final heroUrl = (_page?.heroImageUrl?.isNotEmpty == true)
        ? _page!.heroImageUrl!
        : (widget.heroImageUrl?.isNotEmpty == true)
            ? widget.heroImageUrl!
            : '';

    final subscribers = _page?.subscribers;
    final monthly = _page?.monthlyAudience;
    final latestRelease = _page?.latestRelease;
    final fallbackLatest = _tracks.isNotEmpty ? _tracks.first : null;

    final content = CustomScrollView(
      slivers: [
        // ── Full-bleed hero header ──────────────────────────────────────
        SliverToBoxAdapter(
          child: SizedBox(
            height: 380,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (heroUrl.isNotEmpty)
                  CachedNetworkImage(
                    imageUrl: heroUrl,
                    fit: BoxFit.cover,
                    fadeInDuration: const Duration(milliseconds: 220),
                    placeholder: (_, __) => ColoredBox(
                      color: cs.surfaceContainerLow,
                    ),
                    errorWidget: (_, __, ___) => ColoredBox(
                      color: cs.surfaceContainerLow,
                      child: Icon(
                        Icons.person_rounded,
                        size: 92,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  )
                else
                  ColoredBox(
                    color: cs.surfaceContainerLow,
                    child: _loading
                        ? const SizedBox.shrink()
                        : Icon(
                            Icons.person_rounded,
                            size: 92,
                            color: cs.onSurfaceVariant,
                          ),
                  ),
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: const [0.0, 0.38, 0.78, 1.0],
                      colors: [
                        cs.surface.withValues(alpha: 0.35),
                        Colors.transparent,
                        cs.surface.withValues(alpha: 0.78),
                        cs.surface,
                      ],
                    ),
                  ),
                ),
                SafeArea(
                  bottom: false,
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _HeroCircleButton(
                          icon: Icons.arrow_back_rounded,
                          tooltip: 'Back',
                          onPressed: () => Navigator.of(context).maybePop(),
                        ),
                        _HeroCircleButton(
                          icon: Icons.more_vert_rounded,
                          tooltip: 'More options',
                          onPressed: _tracks.isEmpty
                              ? () {}
                              : () => showTrackActionsSheet(
                                    context,
                                    videoId: _tracks.first.id,
                                    title: _tracks.first.title,
                                    artist:
                                        _tracks.first.artist ?? displayName,
                                    thumbnail:
                                        _tracks.first.artUri?.toString() ?? '',
                                  ),
                        ),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  left: 20,
                  right: 20,
                  bottom: 6,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        displayName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.displayMedium?.copyWith(
                          color: cs.onSurface,
                        ),
                      ),
                      if (subscribers != null && subscribers.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(
                          subscribers,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                      if (monthly != null && monthly.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          monthly,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ] else if ((subscribers == null || subscribers.isEmpty) &&
                          widget.subtitle != null &&
                          widget.subtitle!.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(
                          widget.subtitle!,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),

        // ── 4-button expressive action row ──────────────────────────────
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 22),
            child: Row(
              children: [
                Material(
                  color: _subscribed
                      ? cs.secondaryContainer
                      : cs.surfaceContainerHigh,
                  shape: const StadiumBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: _toggleSubscribe,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 14,
                      ),
                      child: Text(
                        _subscribed ? 'Subscribed' : 'Subscribe',
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: _subscribed
                              ? cs.onSecondaryContainer
                              : cs.onSurface,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                // Radio (left half-pill) + Shuffle (tight inner squircle) + Play (right pill)
                Material(
                  color: cs.surfaceContainerHigh,
                  borderRadius: const BorderRadius.horizontal(
                    left: Radius.circular(24),
                    right: Radius.circular(8),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: _tracks.isEmpty || pc == null
                        ? null
                        : () => pc.playShuffledMedia(_tracks),
                    child: SizedBox(
                      width: 48,
                      height: 48,
                      child: Icon(
                        Icons.sensors_rounded,
                        size: 22,
                        color: cs.onSurface,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 3),
                Material(
                  color: cs.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(8),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: _tracks.isEmpty || pc == null
                        ? null
                        : () => pc.playShuffledMedia(_tracks),
                    child: SizedBox(
                      width: 48,
                      height: 48,
                      child: Icon(
                        Icons.shuffle_rounded,
                        size: 22,
                        color: cs.onSurface,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 3),
                Expanded(
                  child: Material(
                    color: cs.secondary,
                    borderRadius: const BorderRadius.horizontal(
                      left: Radius.circular(8),
                      right: Radius.circular(24),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: _tracks.isEmpty || pc == null
                          ? null
                          : () => pc.playAllMedia(_tracks),
                      child: SizedBox(
                        height: 48,
                        child: Icon(
                          Icons.play_arrow_rounded,
                          size: 26,
                          color: cs.onSecondary,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),

        if (_loading)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.all(32),
              child: Center(
                  child: EmberLoadingIndicator(size: 44, contained: true)),
            ),
          ),

        // ── Real Latest release card ────────────────────────────────────
        if (latestRelease != null || fallbackLatest != null)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Latest release',
                    style: theme.textTheme.headlineSmall?.copyWith(
                      color: cs.onSurface,
                    ),
                  ),
                  const SizedBox(height: 12),
                  _LatestReleaseCard(
                    title: latestRelease?.title ??
                        prettyTitle(fallbackLatest!.title),
                    subtitle: latestRelease?.subtitle ??
                        ((fallbackLatest?.album?.isNotEmpty == true)
                            ? fallbackLatest!.album!
                            : displayName),
                    imageUrl: latestRelease?.thumbnail ??
                        (fallbackLatest?.artUri?.toString() ?? ''),
                    onTap: () {
                      final bid = latestRelease?.browseId;
                      if (bid != null && bid.isNotEmpty) {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => AlbumDetailScreen(
                              album: Album(
                                browseId: bid,
                                title: latestRelease!.title,
                                artist: displayName,
                                thumbnail: latestRelease.thumbnail,
                                year: latestRelease.year?.toString() ?? '',
                              ),
                            ),
                          ),
                        );
                        return;
                      }
                      if (pc != null && _tracks.isNotEmpty) {
                        pc.playAllMedia(_tracks, startIndex: 0);
                      }
                    },
                  ),
                ],
              ),
            ),
          ),

        // ── Top songs (ranked preview + See all) ────────────────────────
        if (_tracks.isNotEmpty) ...[
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 12, 8),
              child: Row(
                children: [
                  Text(
                    'Top songs',
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: cs.onSurface,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  if (_tracks.length > 5)
                    TextButton(
                      style: TextButton.styleFrom(
                        foregroundColor: cs.secondary,
                      ),
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => _AllArtistSongsScreen(
                            artistName: displayName,
                            tracks: _tracks,
                          ),
                        ),
                      ),
                      child: const Text('See all'),
                    ),
                ],
              ),
            ),
          ),
          SliverList.builder(
            itemCount: _tracks.length > 5 ? 5 : _tracks.length,
            itemBuilder: (context, i) => _ArtistSongRow(
              rank: i + 1,
              item: _tracks[i],
              fallbackArtist: displayName,
              onTap: pc == null
                  ? null
                  : () => pc.playAllMedia(_tracks, startIndex: i),
            ),
          ),
        ],

        // ── Albums & EPs carousel ───────────────────────────────────────
        if ((_page?.releases ?? const []).isNotEmpty) ...[
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 12),
              child: Text(
                'Albums & EPs',
                style: theme.textTheme.titleLarge?.copyWith(
                  color: cs.onSurface,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 218,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                itemCount: _page!.releases.length,
                separatorBuilder: (_, __) => const SizedBox(width: 2),
                itemBuilder: (context, i) {
                  final rel = _page!.releases[i];
                  return Align(
                    alignment: Alignment.topLeft,
                    child: SizedBox(
                      width: 160,
                      child: Material(
                        color: Colors.transparent,
                        borderRadius: BorderRadius.circular(20),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(20),
                          onTap: rel.browseId == null || rel.browseId!.isEmpty
                              ? null
                              : () => Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) => AlbumDetailScreen(
                                        album: Album(
                                          browseId: rel.browseId!,
                                          title: rel.title,
                                          artist: displayName,
                                          year: rel.year?.toString() ?? '',
                                          thumbnail: rel.thumbnail,
                                        ),
                                      ),
                                    ),
                                  ),
                          child: Padding(
                            padding: const EdgeInsets.all(8),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(14),
                                  child: rel.thumbnail.isNotEmpty
                                      ? CachedNetworkImage(
                                          imageUrl: rel.thumbnail,
                                          width: 144,
                                          height: 144,
                                          memCacheWidth: 400,
                                          memCacheHeight: 400,
                                          fit: BoxFit.cover,
                                          errorWidget: (_, __, ___) =>
                                              Container(
                                            width: 144,
                                            height: 144,
                                            color: cs.surfaceContainerLow,
                                            child: Icon(Icons.album_rounded,
                                                color: cs.onSurfaceVariant,
                                                size: 36),
                                          ),
                                        )
                                      : Container(
                                          width: 144,
                                          height: 144,
                                          color: cs.surfaceContainerLow,
                                          child: Icon(Icons.album_rounded,
                                              color: cs.onSurfaceVariant,
                                              size: 36),
                                        ),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  rel.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    color: cs.onSurface,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  rel.subtitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ],

        // ── Fans also like carousel ─────────────────────────────────────
        if ((_page?.relatedArtists ?? const []).isNotEmpty) ...[
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 12),
              child: Text(
                'Fans also like',
                style: theme.textTheme.titleLarge?.copyWith(
                  color: cs.onSurface,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 144,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                itemCount: _page!.relatedArtists.length,
                separatorBuilder: (_, __) => const SizedBox(width: 4),
                itemBuilder: (context, i) {
                  final rel = _page!.relatedArtists[i];
                  return Align(
                    alignment: Alignment.topLeft,
                    child: SizedBox(
                      width: 104,
                      child: Material(
                        color: Colors.transparent,
                        borderRadius: BorderRadius.circular(18),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(18),
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => ArtistScreen(
                                name: rel.name,
                                heroImageUrl: rel.thumbnail.isNotEmpty
                                    ? rel.thumbnail
                                    : null,
                              ),
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(8),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                ClipOval(
                                  child: rel.thumbnail.isNotEmpty
                                      ? CachedNetworkImage(
                                          imageUrl: rel.thumbnail,
                                          width: 88,
                                          height: 88,
                                          memCacheWidth: 260,
                                          memCacheHeight: 260,
                                          fit: BoxFit.cover,
                                          errorWidget: (_, __, ___) =>
                                              Container(
                                            width: 88,
                                            height: 88,
                                            color: cs.primaryContainer,
                                            alignment: Alignment.center,
                                            child: Text(
                                              rel.name.isNotEmpty
                                                  ? rel.name[0].toUpperCase()
                                                  : '?',
                                              style: TextStyle(
                                                color: cs.onPrimaryContainer,
                                                fontWeight: FontWeight.w700,
                                                fontSize: 28,
                                              ),
                                            ),
                                          ),
                                        )
                                      : Container(
                                          width: 88,
                                          height: 88,
                                          color: cs.primaryContainer,
                                          alignment: Alignment.center,
                                          child: Text(
                                            rel.name.isNotEmpty
                                                ? rel.name[0].toUpperCase()
                                                : '?',
                                            style: TextStyle(
                                              color: cs.onPrimaryContainer,
                                              fontWeight: FontWeight.w700,
                                              fontSize: 28,
                                            ),
                                          ),
                                        ),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  rel.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: theme.textTheme.labelMedium?.copyWith(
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
                  );
                },
              ),
            ),
          ),
        ],

        // ── About card ──────────────────────────────────────────────────
        if ((_page?.description != null && _page!.description!.isNotEmpty) ||
            (_page?.monthlyAudience != null &&
                _page!.monthlyAudience!.isNotEmpty))
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'About',
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: cs.onSurface,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Material(
                    color: cs.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(20),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => _showAboutSheet(
                        context,
                        artistName: displayName,
                        description: _page?.description,
                        monthlyAudience: _page?.monthlyAudience,
                        subscribers: _page?.subscribers,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(18),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (_page?.description != null &&
                                _page!.description!.isNotEmpty) ...[
                              Text(
                                _page!.description!,
                                maxLines: 5,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: cs.onSurfaceVariant,
                                  height: 1.45,
                                ),
                              ),
                              const SizedBox(height: 12),
                            ],
                            Row(
                              children: [
                                if (_page?.monthlyAudience != null &&
                                    _page!.monthlyAudience!.isNotEmpty)
                                  Expanded(
                                    child: Text(
                                      _page!.monthlyAudience!,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style:
                                          theme.textTheme.labelLarge?.copyWith(
                                        color: cs.secondary,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  )
                                else
                                  Expanded(
                                    child: Text(
                                      'Read more',
                                      style:
                                          theme.textTheme.labelLarge?.copyWith(
                                        color: cs.secondary,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                Icon(
                                  Icons.chevron_right_rounded,
                                  size: 20,
                                  color: cs.secondary,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        const SliverToBoxAdapter(child: SizedBox(height: 24)),
      ],
    );

    final withScrim = Stack(
      children: [
        content,
        // Subtle status-bar scrim so scrolled content never collides with clock.
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: MediaQuery.viewPaddingOf(context).top + 20,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    cs.surface.withValues(alpha: 0.82),
                    cs.surface.withValues(alpha: 0.0),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );

    return Scaffold(
      backgroundColor: cs.surface,
      body: pc == null
          ? withScrim
          : ScreenWithMiniPlayer(reserveSpace: true, child: withScrim),
    );
  }
}

class _ArtistSongRow extends StatelessWidget {
  final int rank;
  final MediaItem item;
  final String fallbackArtist;
  final VoidCallback? onTap;

  const _ArtistSongRow({
    required this.rank,
    required this.item,
    required this.fallbackArtist,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final thumb = sizedThumb(item.artUri?.toString(), ThumbnailSize.tile);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                SizedBox(
                  width: 22,
                  child: Text(
                    '$rank',
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: rank == 1 ? cs.secondary : cs.onSurfaceVariant,
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: thumb.isNotEmpty
                      ? CachedNetworkImage(
                          imageUrl: thumb,
                          width: 48,
                          height: 48,
                          memCacheWidth: 150,
                          memCacheHeight: 150,
                          fit: BoxFit.cover,
                          errorWidget: (_, __, ___) => _placeholder(cs),
                        )
                      : _placeholder(cs),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        prettyTitle(item.title),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: cs.onSurface,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        prettyTitle(item.artist ?? fallbackArtist),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'More options',
                  icon: Icon(
                    Icons.more_vert_rounded,
                    color: cs.onSurfaceVariant,
                  ),
                  onPressed: () => showTrackActionsSheet(
                    context,
                    videoId: item.id,
                    title: item.title,
                    artist: item.artist ?? fallbackArtist,
                    thumbnail: item.artUri?.toString() ?? '',
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _placeholder(ColorScheme cs) => Container(
        width: 48,
        height: 48,
        color: cs.surfaceContainerLow,
        child: Icon(Icons.music_note_rounded, color: cs.onSurfaceVariant),
      );
}

class _AllArtistSongsScreen extends StatelessWidget {
  final String artistName;
  final List<MediaItem> tracks;

  const _AllArtistSongsScreen({
    required this.artistName,
    required this.tracks,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final pc =
        Get.isRegistered<PlayerController>() ? Get.find<PlayerController>() : null;
    final list = ListView.builder(
      padding: EdgeInsets.fromLTRB(
        0,
        8,
        0,
        MediaQuery.viewPaddingOf(context).bottom + 96,
      ),
      itemCount: tracks.length,
      itemBuilder: (context, i) => _ArtistSongRow(
        rank: i + 1,
        item: tracks[i],
        fallbackArtist: artistName,
        onTap: pc == null
            ? null
            : () => pc.playAllMedia(tracks, startIndex: i),
      ),
    );

    return Scaffold(
      backgroundColor: cs.surface,
      appBar: AppBar(
        backgroundColor: cs.surface,
        title: Text('$artistName · ${tracks.length} songs'),
      ),
      body: pc == null ? list : ScreenWithMiniPlayer(child: list),
    );
  }
}

class _LatestReleaseCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final String imageUrl;
  final VoidCallback onTap;

  const _LatestReleaseCard({
    required this.title,
    required this.subtitle,
    required this.imageUrl,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Material(
      color: cs.surfaceContainerLow,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: imageUrl.isNotEmpty
                    ? CachedNetworkImage(
                        imageUrl: sizedThumb(imageUrl, ThumbnailSize.card),
                        width: 72,
                        height: 72,
                        fit: BoxFit.cover,
                        errorWidget: (_, __, ___) => Container(
                          width: 72,
                          height: 72,
                          color: cs.surfaceContainer,
                          child: Icon(
                            Icons.music_note_rounded,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      )
                    : Container(
                        width: 72,
                        height: 72,
                        color: cs.surfaceContainer,
                        child: Icon(
                          Icons.music_note_rounded,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: cs.onSurface,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HeroCircleButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  const _HeroCircleButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return IconButton.filledTonal(
      tooltip: tooltip,
      style: IconButton.styleFrom(
        minimumSize: const Size(44, 44),
        backgroundColor: Colors.black.withValues(alpha: 0.72),
        foregroundColor: Colors.white,
        shape: const CircleBorder(),
      ),
      icon: Icon(icon),
      onPressed: onPressed,
    );
  }
}

void _showAboutSheet(
  BuildContext context, {
  required String artistName,
  String? description,
  String? monthlyAudience,
  String? subscribers,
}) {
  final theme = Theme.of(context);
  final cs = theme.colorScheme;
  final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
  final maxH = MediaQuery.sizeOf(context).height * 0.78;

  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: cs.surfaceContainerLow,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (sheetCtx) {
      return ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxH),
        child: Padding(
          padding: EdgeInsets.fromLTRB(24, 0, 24, bottomInset + 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'About $artistName',
                style: theme.textTheme.headlineSmall?.copyWith(
                  color: cs.onSurface,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if ((subscribers != null && subscribers.isNotEmpty) ||
                  (monthlyAudience != null && monthlyAudience.isNotEmpty)) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (monthlyAudience != null && monthlyAudience.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: cs.primaryContainer.withValues(alpha: 0.45),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          monthlyAudience,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: cs.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    if (subscribers != null && subscribers.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: cs.surfaceContainerHigh,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          subscribers,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: cs.onSurfaceVariant,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
              if (description != null && description.isNotEmpty) ...[
                const SizedBox(height: 16),
                Flexible(
                  child: SingleChildScrollView(
                    child: SelectableText(
                      description,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: cs.onSurface.withValues(alpha: 0.9),
                        height: 1.55,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    },
  );
}
