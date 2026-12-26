// ui/now_playing/now_playing_screen.dart
//
// Full-screen player. Pure UI over the existing PlayerController /
// LyricsController / MyAudioHandler — no playback logic is duplicated here.
// The artwork uses a Hero (tag `np-art`) shared with the mini-player so the
// expand/collapse transition is a true shared-element morph.

import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:audio_service/audio_service.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

import '../../controllers/download_controller.dart';
import '../../controllers/lyrics_controller.dart';
import '../../controllers/player_controller.dart';
import '../../services/library_service.dart';
import '../../services/thumb_util.dart';
import '../../services/share_helper.dart';
import '../../services/yt_music_service.dart';
import '../app_theme.dart';
import '../artist/artist_screen.dart';
import '../theme/dynamic_color_controller.dart';
import '../theme/glass.dart';
import '../theme/motion.dart';
import '../ui_helpers.dart';
import '../widgets/common_widgets.dart';
import '../queue/queue_screen.dart';

part 'now_playing_top_bar.dart';
part 'now_playing_controls.dart';
part 'now_playing_lyrics.dart';
part 'now_playing_sheets.dart';

const String kNowPlayingArtTag = 'np-art';

/// Volume slider only makes sense where there's no OS hardware volume path
/// wired to the app — i.e. the desktop backends (media_kit). Matches where the
/// desktop NowPlayingBar exposes its own volume slider.
final bool _isDesktop =
    Platform.isLinux || Platform.isWindows || Platform.isMacOS;

class NowPlayingScreen extends StatelessWidget {
  const NowPlayingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final baseTheme = Theme.of(context);
    final pc = Get.find<PlayerController>();
    final colors = Get.find<DynamicColorController>();

    return Obx(() {
      final song = pc.currentSong.value;
      final cs = baseTheme.colorScheme;
      // Artwork-derived color tints the top fade only; text and controls stay
      // on the app theme's accessible colorScheme.
      final glow = song != null ? colors.accent.value : cs.primary;

      return Scaffold(
        backgroundColor: cs.surface,
        // Never let the soft keyboard (e.g. still open from Search during the
        // expand transition) squeeze the body — it caused a transient overflow.
        resizeToAvoidBottomInset: false,
        body: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: cs.surface),
            // Full-bleed layout starts right behind the status bar; inner
            // controls apply their own top/bottom viewPadding insets.
            _PlayerBody(pc: pc, glow: glow),
            _LyricsOverlay(),
          ],
        ),
      );
    });
  }
}

class _PlayerBody extends StatefulWidget {
  final PlayerController pc;
  final Color glow;
  const _PlayerBody({required this.pc, required this.glow});

  @override
  State<_PlayerBody> createState() => _PlayerBodyState();
}

class _PlayerBodyState extends State<_PlayerBody>
    with SingleTickerProviderStateMixin {
  // One controller drives a single GROUPED reveal: the top bar and the whole
  // control cluster fade + rise in unison (not a 5-stage cascade) while the
  // artwork morphs in via the Hero. Presenting the controls together — rather
  // than staggering them in over 600ms — is the Apple-Music move: the screen
  // reads "ready" almost immediately instead of waiting for the last row.
  // 300ms total = a ~60ms lead (Interval start 0.2) so it begins as the art
  // lands, then a 240ms decelerate reveal.
  late final AnimationController _entrance = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 300),
  )..forward();

  late final Animation<double> _content = CurvedAnimation(
    parent: _entrance,
    curve: const Interval(0.2, 1.0, curve: AppMotion.decelerate),
  );

  @override
  void dispose() {
    _entrance.dispose();
    super.dispose();
  }

  /// Fade + gentle 8px rise, shared by every revealed group so they move as
  /// one (a grouped reveal, not a cascade).
  Widget _reveal(Widget child) {
    return AnimatedBuilder(
      animation: _content,
      child: child,
      builder: (_, c) => Opacity(
        opacity: _content.value.clamp(0.0, 1.0),
        child: Transform.translate(
          offset: Offset(0, (1 - _content.value.clamp(0.0, 1.0)) * 8),
          child: c,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pc = widget.pc;
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final size = MediaQuery.sizeOf(context);
    final viewPad = MediaQuery.viewPaddingOf(context);
    // Full-bleed hero art spans edge-to-edge down to just past the middle.
    final artHeight = (size.height * 0.56).clamp(320.0, 560.0);

    return Stack(
      fit: StackFit.expand,
      children: [
        // ── Full-bleed edge-to-edge swipeable artwork ───────────────────
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: artHeight,
          child: Stack(
            fit: StackFit.expand,
            children: [
              _SwipeableArtwork(pc: pc),
              // Subtle top scrim for drag handle / status bar legibility.
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: viewPad.top + 88,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          cs.surface.withValues(alpha: 0.72),
                          cs.surface.withValues(alpha: 0.28),
                          cs.surface.withValues(alpha: 0.0),
                        ],
                        stops: const [0.0, 0.55, 1.0],
                      ),
                    ),
                  ),
                ),
              ),
              // Smooth bottom fade into solid obsidian surface (#0C0D11).
              Positioned(
                left: 0,
                right: 0,
                bottom: -1,
                height: artHeight * 0.58,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          cs.surface.withValues(alpha: 0.0),
                          cs.surface.withValues(alpha: 0.35),
                          cs.surface.withValues(alpha: 0.85),
                          cs.surface,
                        ],
                        stops: const [0.0, 0.42, 0.8, 1.0],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),

        // ── Top handle + context label (tap chevron or swipe down) ──────
        Positioned(
          top: viewPad.top + 6,
          left: 16,
          right: 16,
          child: _reveal(
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => Navigator.of(context).maybePop(),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 6,
                    ),
                    child: Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: cs.onSurface.withValues(alpha: 0.42),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    IconButton.filledTonal(
                      tooltip: 'Collapse',
                      style: IconButton.styleFrom(
                        minimumSize: const Size(44, 44),
                        backgroundColor: Colors.black.withValues(alpha: 0.72),
                        foregroundColor: Colors.white,
                        shape: const CircleBorder(),
                      ),
                      icon: const Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 24,
                      ),
                      onPressed: () => Navigator.of(context).maybePop(),
                    ),
                    Expanded(
                      child: Obx(() {
                        final song = pc.currentSong.value;
                        final album = (song?.album ?? '').trim();
                        final label = album.isNotEmpty
                            ? 'Playing from $album'
                            : 'Now playing';
                        return Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: cs.onSurface.withValues(alpha: 0.92),
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.1,
                          ),
                        );
                      }),
                    ),
                    Obx(() {
                      final speed = pc.playbackSpeed.value;
                      if ((speed - 1.0).abs() < 0.01) {
                        return const SizedBox(width: 44);
                      }
                      final label = speed == speed.roundToDouble()
                          ? '${speed.toStringAsFixed(0)}.0x'
                          : '${speed}x';
                      return ActionChip(
                        visualDensity: VisualDensity.compact,
                        label: Text(label),
                        labelStyle: theme.textTheme.labelSmall?.copyWith(
                          color: cs.primary,
                          fontWeight: FontWeight.w700,
                        ),
                        side: BorderSide(
                          color: cs.primary.withValues(alpha: 0.5),
                        ),
                        onPressed: () => _TopBar()._showSpeedSheet(context, pc),
                      );
                    }),
                  ],
                ),
              ],
            ),
          ),
        ),

        // ── Bottom controls cluster ─────────────────────────────────────
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              24,
              0,
              24,
              viewPad.bottom + 10,
            ),
            child: _reveal(
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Title, Artist, Star (Like), More
                  Obx(() {
                    final song = pc.currentSong.value;
                    final artist = YtMusicService.cleanArtistLabel(
                      song?.artist ?? '',
                    );
                    final liked = pc.isCurrentSongLiked.value;
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: AnimatedSwitcher(
                            duration: reducedMotion
                                ? Duration.zero
                                : const Duration(milliseconds: 240),
                            switchInCurve: AppMotion.emphasizedDecelerate,
                            switchOutCurve: AppMotion.standardAccelerate,
                            transitionBuilder: (child, anim) {
                              if (reducedMotion) return child;
                              return FadeTransition(
                                opacity: anim,
                                child: SlideTransition(
                                  position: Tween<Offset>(
                                    begin: const Offset(0, 0.12),
                                    end: Offset.zero,
                                  ).animate(anim),
                                  child: child,
                                ),
                              );
                            },
                            child: Align(
                              key: ValueKey(song?.id ?? 'none'),
                              alignment: Alignment.centerLeft,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    prettyTitle(
                                      song?.title ?? 'Nothing playing',
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style:
                                        theme.textTheme.headlineSmall?.copyWith(
                                      fontSize: 22,
                                      fontWeight: FontWeight.w700,
                                      color: cs.onSurface,
                                      letterSpacing: -0.3,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  GestureDetector(
                                    onTap: () {
                                      final clean = prettyTitle(artist)
                                          .split(',')
                                          .first
                                          .trim();
                                      if (clean.isEmpty) return;
                                      Navigator.of(context).push(
                                        MaterialPageRoute(
                                          builder: (_) => ArtistScreen(
                                            name: clean,
                                          ),
                                        ),
                                      );
                                    },
                                    child: Text(
                                      prettyTitle(artist),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style:
                                          theme.textTheme.bodyLarge?.copyWith(
                                        color: cs.onSurfaceVariant,
                                        fontWeight: FontWeight.w400,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        IconButton.filledTonal(
                          isSelected: liked,
                          tooltip: liked ? 'Unlike song' : 'Like song',
                          style: IconButton.styleFrom(
                            minimumSize: const Size(44, 44),
                            backgroundColor: cs.surfaceContainerHigh
                                .withValues(alpha: 0.82),
                            foregroundColor: cs.onSurface,
                          ),
                          onPressed: pc.toggleLike,
                          icon: Icon(
                            Icons.favorite_border_rounded,
                            size: 22,
                            color: cs.secondary,
                          ),
                          selectedIcon: Icon(
                            Icons.favorite_rounded,
                            size: 22,
                            color: cs.secondary,
                          ),
                        ),
                        const SizedBox(width: 6),
                        IconButton.filledTonal(
                          tooltip: 'More options',
                          style: IconButton.styleFrom(
                            minimumSize: const Size(44, 44),
                            backgroundColor: cs.surfaceContainerHigh
                                .withValues(alpha: 0.82),
                            foregroundColor: cs.onSurface,
                          ),
                          onPressed: () => _TopBar()._showMoreSheet(context),
                          icon: Icon(
                            Icons.more_horiz_rounded,
                            size: 22,
                            color: cs.onSurface,
                          ),
                        ),
                      ],
                    );
                  }),

                  // ── Synced lyric snippet pill ─────────────────────────
                  if (Get.isRegistered<LyricsController>())
                    Obx(() {
                      final lc = Get.find<LyricsController>();
                      final available = lc.isAvailable.value;
                      String snippet = '';
                      if (lc.hasSynced.value && lc.parsedLyrics.isNotEmpty) {
                        final idx = lc.activeIndex.value;
                        final lines = lc.parsedLyrics;
                        if (idx >= 0 && idx < lines.length) {
                          snippet = lines[idx].text.trim();
                        } else {
                          // Before the first timestamp, preview the opening line.
                          snippet = lines.first.text.trim();
                        }
                      } else if (lc.plainLyrics.value.isNotEmpty) {
                        snippet = lc.plainLyrics.value
                            .split('\n')
                            .map((l) => l.trim())
                            .firstWhere((l) => l.isNotEmpty, orElse: () => '');
                      }
                      if (snippet.isEmpty && !available) {
                        return const SizedBox(height: 16);
                      }
                      final display =
                          snippet.isNotEmpty ? snippet : 'Live lyrics';
                      return Padding(
                        padding: const EdgeInsets.only(top: 18, bottom: 18),
                        child: Material(
                          color: cs.surfaceContainerLow,
                          borderRadius: BorderRadius.circular(999),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: lc.openLyrics,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 13,
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.music_note_rounded,
                                    size: 18,
                                    color: cs.secondary,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: ClipRect(
                                      child: AnimatedSwitcher(
                                        duration: reducedMotion
                                            ? Duration.zero
                                            : const Duration(milliseconds: 340),
                                        reverseDuration: reducedMotion
                                            ? Duration.zero
                                            : const Duration(milliseconds: 220),
                                        switchInCurve: Curves.easeOutCubic,
                                        switchOutCurve: Curves.easeInCubic,
                                        transitionBuilder: (child, anim) {
                                          if (reducedMotion) return child;
                                          final isIncoming =
                                              child.key == ValueKey(display);
                                          final slide = Tween<Offset>(
                                            begin: Offset(
                                              0,
                                              isIncoming ? 0.55 : -0.55,
                                            ),
                                            end: Offset.zero,
                                          ).animate(anim);
                                          return FadeTransition(
                                            opacity: anim,
                                            child: SlideTransition(
                                              position: slide,
                                              child: child,
                                            ),
                                          );
                                        },
                                        layoutBuilder: (current, previous) =>
                                            Stack(
                                          alignment: Alignment.centerLeft,
                                          children: [
                                            ...previous,
                                            if (current != null) current,
                                          ],
                                        ),
                                        child: Text(
                                          display,
                                          key: ValueKey(display),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.textTheme.bodyMedium
                                              ?.copyWith(
                                            color: snippet.isNotEmpty
                                                ? cs.onSurface
                                                : cs.onSurfaceVariant,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Icon(
                                    Icons.chevron_right_rounded,
                                    size: 18,
                                    color: cs.onSurfaceVariant,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    }),

                  _SeekBar(pc: pc),
                  const SizedBox(height: 22),
                  _Controls(pc: pc),
                  if (_isDesktop) ...[
                    const SizedBox(height: AppSpacing.stackSm),
                    _VolumeBar(pc: pc),
                  ],
                  const SizedBox(height: 20),
                  _SecondaryBar(pc: pc),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Apple-Music-style swipeable artwork: drag the cover LEFT → next track,
/// RIGHT → previous. The art follows the finger (with a slight shrink/fade),
/// then completes a carousel: the current cover slides off in the drag
/// direction and the new track's cover slides in from the opposite edge. A
/// short drag springs back. Navigation routes through the existing
/// PlayerController.next/prev, so the queue / recommendations are untouched.
///
/// The incoming cover is driven by the PEEKED next/prev track (pc.peekNext /
/// peekPrev), not the reactive currentSong — so the correct art shows the
/// instant it slides in, instead of briefly flashing the outgoing cover while
/// the player catches up. Neighbour images are precached on drag start.
class _SwipeableArtwork extends StatefulWidget {
  final PlayerController pc;
  const _SwipeableArtwork({required this.pc});

  @override
  State<_SwipeableArtwork> createState() => _SwipeableArtworkState();
}

class _SwipeableArtworkState extends State<_SwipeableArtwork>
    with SingleTickerProviderStateMixin {
  // Live horizontal offset of the cover. A ValueNotifier (not setState) so each
  // drag/animation frame repaints only the Transform layer, never the whole
  // Now Playing tree.
  final ValueNotifier<double> _dragX = ValueNotifier(0);
  late final AnimationController _slide = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 240));
  bool _busy = false; // a commit animation is running — ignore new drags

  // While sliding a new track in, show ITS art directly (peeked ahead of the
  // player) so we never flash the outgoing cover. Cleared once currentSong
  // catches up (they then show the same image, so it's seamless).
  String? _incomingArt;
  String? _incomingId;

  @override
  void dispose() {
    _slide.dispose();
    _dragX.dispose();
    super.dispose();
  }

  double get _travel => MediaQuery.sizeOf(context).width;

  void _animate(double from, double to,
      {Curve curve = Curves.easeOutCubic, VoidCallback? then}) {
    _slide.reset();
    final tween = Tween(begin: from, end: to)
        .animate(CurvedAnimation(parent: _slide, curve: curve));
    void tick() => _dragX.value = tween.value;
    tween.addListener(tick);
    _slide.forward().whenComplete(() {
      tween.removeListener(tick);
      if (!mounted) return;
      then?.call();
    });
  }

  String _artOf(MediaItem? item) =>
      sizedThumb(item?.artUri?.toString(), ThumbnailSize.art);

  void _precacheNeighbours() {
    for (final item in [widget.pc.peekNext(), widget.pc.peekPrev()]) {
      final url = _artOf(item);
      if (url.isNotEmpty) {
        precacheImage(CachedNetworkImageProvider(url), context)
            .catchError((_) {});
      }
    }
  }

  void _commit(bool next) {
    _busy = true;
    final peeked = next ? widget.pc.peekNext() : widget.pc.peekPrev();
    final w = _travel;
    // Phase 1: slide the current cover fully off in the drag direction.
    _animate(_dragX.value, next ? -w : w, curve: Curves.easeIn, then: () {
      // Pin the incoming cover to the peeked track so it shows correct art
      // immediately, then switch tracks and slide it in from the far edge.
      if (peeked != null) {
        _incomingArt = _artOf(peeked);
        _incomingId = peeked.id;
      }
      next ? widget.pc.next() : widget.pc.prev();
      _dragX.value = next ? w : -w;
      _animate(_dragX.value, 0, then: () => _busy = false);
    });
  }

  void _onDragEnd(DragEndDetails d) {
    if (_busy) return;
    final w = _travel;
    final v = d.primaryVelocity ?? 0;
    final x = _dragX.value;
    final passed = x.abs() > w * 0.25;
    // A fast fling wins on velocity; otherwise commit if dragged far enough.
    if (v < -600 || (x < 0 && passed && v <= 0)) {
      _commit(true); // swipe left → next
    } else if (v > 600 || (x > 0 && passed && v >= 0)) {
      _commit(false); // swipe right → previous
    } else {
      _animate(x, 0); // not enough — spring back
    }
  }

  /// Builds the square Hero cover for [artUrl] with 8dp corners and 10dp shadow.
  Widget _cover(String artUrl) {
    final cs = Theme.of(context).colorScheme;
    final memW = (MediaQuery.sizeOf(context).width *
            MediaQuery.devicePixelRatioOf(context))
        .round()
        .clamp(1, 2048);

    Widget buildArt() {
      if (artUrl.isEmpty) {
        return Container(
          color: cs.surfaceContainerHigh,
          child: Icon(Icons.music_note_rounded,
              size: 80, color: cs.onSurfaceVariant),
        );
      }
      return CachedNetworkImage(
        imageUrl: artUrl,
        fit: BoxFit.cover,
        memCacheWidth: memW,
      );
    }

    return Hero(
      tag: kNowPlayingArtTag,
      createRectTween: (begin, end) => RectTween(begin: begin, end: end),
      child: SizedBox.expand(
        child: buildArt(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pc = widget.pc;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragStart: (_) {
        if (!_busy) {
          _slide.stop();
          _precacheNeighbours();
        }
      },
      onHorizontalDragUpdate: (d) {
        if (!_busy) _dragX.value += d.delta.dx;
      },
      onHorizontalDragEnd: _onDragEnd,
      child: Obx(() {
        final song = pc.currentSong.value;
        final liveArt = _artOf(song);
        // Once the player has switched to the track we slid in, drop the
        // override (they now resolve to the same image — seamless).
        if (_incomingId != null && song?.id == _incomingId) {
          _incomingArt = null;
          _incomingId = null;
        }
        return ValueListenableBuilder<double>(
          valueListenable: _dragX,
          builder: (context, dx, _) {
            final w = MediaQuery.sizeOf(context).width;
            final p = (dx.abs() / (w == 0 ? 1 : w)).clamp(0.0, 1.0);
            return Transform.translate(
              offset: Offset(dx, 0),
              child: Transform.scale(
                scale: 1 - p * 0.06,
                child: Opacity(
                    opacity: 1 - p * 0.30,
                    child: _cover(_incomingArt ?? liveArt)),
              ),
            );
          },
        );
      }),
    );
  }
}

