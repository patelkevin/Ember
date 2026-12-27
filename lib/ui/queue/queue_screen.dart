// ui/queue/queue_screen.dart
//
// "Queue" tab — a live, sectioned view of the playback queue from the existing
// MyAudioHandler (queue + mediaItem BehaviorSubjects). Sections mirror the
// playback model: Now playing → Next in queue (the user-added songs) → Next up
// (context + autoplay). Only upcoming songs are shown. Rows swipe left to
// remove, long-press for actions, tap to jump. No queue state is duplicated —
// user-section membership comes from handler.userQueuedIds.

import 'dart:math' as math;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../controllers/player_controller.dart';
import '../../services/audio_handler.dart';
import '../../services/thumb_util.dart';
import '../app_theme.dart';
import '../ui_helpers.dart';
import '../widgets/common_widgets.dart';
import '../widgets/track_actions.dart';

class QueueScreen extends StatelessWidget {
  const QueueScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final pc = Get.find<PlayerController>();
    return SafeArea(
      bottom: false,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
                AppSpacing.screenMargin, 16, AppSpacing.screenMargin, 8),
            child: Row(
              children: [
                Expanded(
                    child: Text('Queue',
                        style: theme.textTheme.headlineLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: cs.onSurface,
                        ))),
                QueueClearButton(pc: pc),
              ],
            ),
          ),
          const Expanded(
            child: QueueView(bottomPadding: AppSpacing.bottomDock),
          ),
        ],
      ),
    );
  }
}

/// The quiet "Clear" text action (clears everything but the current song).
class QueueClearButton extends StatelessWidget {
  final PlayerController pc;
  const QueueClearButton({super.key, required this.pc});

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: () async {
        AppHaptics.selection();
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Clear queue?'),
            content: const Text(
                'Removes upcoming songs while keeping the current track playing.'),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                child: const Text('Clear'),
              ),
            ],
          ),
        );
        if (confirmed == true) {
          pc.clearQueue();
        }
      },
      child: const Text('Clear'),
    );
  }
}

/// The live, sectioned queue — shared by the Queue tab and the Up next sheet.
/// Rebuilds from the handler's queue + mediaItem streams; no state is copied.
class QueueView extends StatelessWidget {
  /// Drives the list (the sheet passes its DraggableScrollableSheet's).
  final ScrollController? controller;
  final double bottomPadding;

  /// Shown right after "Now playing" (the sheet's "More like this").
  final Widget? afterNowPlaying;

  /// When true (default in the bottom sheet), rows show clean `⋮` actions.
  /// When false (unlocked), rows show drag handles on the left and remove/select
  /// controls on the right.
  final bool locked;

  const QueueView({
    super.key,
    this.controller,
    this.bottomPadding = 24,
    this.afterNowPlaying,
    this.locked = true,
  });

  @override
  Widget build(BuildContext context) {
    final handler = Get.find<PlayerController>().audioHandler;
    return StreamBuilder<List<MediaItem>>(
      stream: handler.queue,
      initialData: handler.queue.value,
      builder: (_, snap) {
        final queue = snap.data ?? const <MediaItem>[];
        if (queue.isEmpty) {
          return ListView(
            controller: controller,
            children: const [
              SizedBox(height: 48),
              EmptyState(
                icon: Icons.queue_music_rounded,
                title: 'Nothing queued',
                message: 'Play a song to build your queue.',
              ),
            ],
          );
        }
        return StreamBuilder<MediaItem?>(
          stream: handler.mediaItem,
          initialData: handler.mediaItem.value,
          builder: (_, curSnap) {
            return _QueueList(
              controller: controller,
              bottomPadding: bottomPadding,
              afterNowPlaying: afterNowPlaying,
              queue: queue,
              currentId: curSnap.data?.id,
              userIds: handler is MyAudioHandler
                  ? handler.userQueuedIds.toSet()
                  : const <String>{},
              onJump: handler.skipToQueueItem,
              onRemove: handler.removeQueueItem,
              onMove: handler is MyAudioHandler ? handler.moveQueueItem : null,
              locked: locked,
            );
          },
        );
      },
    );
  }
}

class _QueueList extends StatelessWidget {
  final ScrollController? controller;
  final double bottomPadding;
  final Widget? afterNowPlaying;
  final List<MediaItem> queue;
  final String? currentId;
  final Set<String> userIds;
  final void Function(int index) onJump;
  final Future<void> Function(MediaItem item) onRemove;
  final Future<void> Function(int oldIndex, int newIndex)? onMove;
  final bool locked;

  const _QueueList({
    required this.controller,
    required this.bottomPadding,
    required this.afterNowPlaying,
    required this.queue,
    required this.currentId,
    required this.userIds,
    required this.onJump,
    required this.onRemove,
    this.onMove,
    this.locked = true,
  });

  @override
  Widget build(BuildContext context) {
    final curIdx =
        currentId == null ? -1 : queue.indexWhere((m) => m.id == currentId);

    // Upcoming indices split into the user section and the rest, in queue order.
    final upcoming = [
      for (var i = curIdx + 1; i < queue.length; i++) i,
    ];
    final userList =
        upcoming.where((i) => userIds.contains(queue[i].id)).toList();
    final restList =
        upcoming.where((i) => !userIds.contains(queue[i].id)).toList();

    final slivers = <Widget>[];
    if (curIdx != -1) {
      slivers.add(
        SliverToBoxAdapter(child: _header(context, 'Now playing', first: true)),
      );
      slivers.add(
        SliverToBoxAdapter(child: _tile(context, curIdx, isCurrent: true)),
      );
    }
    if (afterNowPlaying != null) {
      slivers.add(SliverToBoxAdapter(child: afterNowPlaying!));
    }
    if (userList.isNotEmpty) {
      slivers.add(
        SliverToBoxAdapter(
          child: _header(context, 'Next in queue', first: slivers.isEmpty),
        ),
      );
      slivers.add(_reorderableSection(context, userList));
    }
    if (restList.isNotEmpty) {
      slivers.add(
        SliverToBoxAdapter(
          child: _header(
            context,
            userList.isEmpty && curIdx == -1 ? 'Queue' : 'Next up',
            first: slivers.isEmpty,
          ),
        ),
      );
      slivers.add(_reorderableSection(context, restList));
    }
    // Songs already played sit behind one collapsed row at the bottom.
    if (curIdx > 0) {
      slivers.add(
        SliverToBoxAdapter(
          child: _PreviouslyPlayed(
            count: curIdx,
            rows: [
              for (var i = 0; i < curIdx; i++) _tile(context, i, past: true),
            ],
          ),
        ),
      );
    }
    slivers.add(SliverToBoxAdapter(child: SizedBox(height: bottomPadding)));

    return CustomScrollView(
      controller: controller,
      slivers: slivers,
    );
  }

  Widget _reorderableSection(BuildContext context, List<int> indices) {
    if (onMove == null) {
      return SliverList(
        delegate: SliverChildBuilderDelegate(
          (_, pos) => _tile(context, indices[pos]),
          childCount: indices.length,
        ),
      );
    }
    return SliverReorderableList(
      itemCount: indices.length,
      onReorderItem: (oldPos, newPos) {
        if (oldPos == newPos ||
            oldPos < 0 ||
            oldPos >= indices.length ||
            newPos < 0 ||
            newPos >= indices.length) {
          return;
        }
        AppHaptics.light();
        onMove!(indices[oldPos], indices[newPos]);
      },
      proxyDecorator: (child, _, animation) {
        return Material(
          color: Theme.of(context).colorScheme.surfaceContainerHigh,
          elevation: 6,
          borderRadius: BorderRadius.circular(14),
          clipBehavior: Clip.antiAlias,
          child: child,
        );
      },
      itemBuilder: (context, pos) {
        final queueIdx = indices[pos];
        final item = queue[queueIdx];
        return KeyedSubtree(
          key: ValueKey('reorder-${item.id}-$queueIdx'),
          child: _tile(context, queueIdx, dragIndex: pos),
        );
      },
    );
  }

  Widget _header(BuildContext context, String text, {bool first = false}) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Padding(
      padding: EdgeInsets.fromLTRB(AppSpacing.screenMargin, first ? 8 : 22,
          AppSpacing.screenMargin, 10),
      child: Text(
        text,
        style: theme.textTheme.titleMedium?.copyWith(
          color: cs.onSurface,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _tile(BuildContext context, int index,
      {bool isCurrent = false, bool past = false, int? dragIndex}) {
    final item = queue[index];
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final durStr =
        item.duration != null && item.duration! > Duration.zero
            ? fmtDuration(item.duration!)
            : '';
    final artistStr = item.artist ?? '';
    final subtitle = durStr.isNotEmpty
        ? (artistStr.isNotEmpty ? '$artistStr · $durStr' : durStr)
        : artistStr;
    final artUrl = sizedThumb(item.artUri?.toString(), ThumbnailSize.tile);

    void openActions() => showTrackActionsSheet(
          context,
          videoId: item.id,
          title: item.title,
          artist: artistStr,
          thumbnail: item.artUri?.toString() ?? '',
          duration: item.duration,
        );

    final row = InkWell(
      onTap: () => onJump(index),
      onLongPress: openActions,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          !locked && dragIndex != null ? 6 : 12,
          9,
          6,
          9,
        ),
        child: Row(
          children: [
            if (!locked && dragIndex != null)
              ReorderableDragStartListener(
                index: dragIndex,
                child: Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Icon(
                    Icons.drag_indicator_rounded,
                    color: isCurrent
                        ? cs.onPrimaryContainer
                        : cs.onSurfaceVariant,
                    size: 22,
                  ),
                ),
              ),
            if (isCurrent)
              _QueueCookieThumb(imageUrl: artUrl, size: 48)
            else
              ArtImage(url: artUrl, size: 48, radius: 10),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: isCurrent ? cs.onPrimaryContainer : cs.onSurface,
                      fontWeight:
                          isCurrent ? FontWeight.w700 : FontWeight.w600,
                      fontSize: 15,
                    ),
                  ),
                  if (subtitle.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: isCurrent
                            ? cs.onPrimaryContainer.withValues(alpha: 0.78)
                            : cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (locked)
              IconButton(
                tooltip: 'More actions',
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  Icons.more_vert_rounded,
                  color: isCurrent
                      ? cs.onPrimaryContainer
                      : cs.onSurfaceVariant,
                  size: 20,
                ),
                onPressed: openActions,
              )
            else if (!isCurrent && !past)
              IconButton(
                tooltip: 'Remove from queue',
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  Icons.close_rounded,
                  color: cs.onSurfaceVariant,
                  size: 20,
                ),
                onPressed: () {
                  AppHaptics.light();
                  onRemove(item);
                },
              ),
          ],
        ),
      ),
    );

    if (isCurrent) {
      return Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.screenMargin,
          vertical: 3,
        ),
        child: Material(
          color: cs.primaryContainer.withValues(alpha: 0.65),
          borderRadius: BorderRadius.circular(999),
          clipBehavior: Clip.antiAlias,
          child: row,
        ),
      );
    }

    // The current song can't be swiped away, and history stays put; upcoming
    // rows swipe left to remove.
    if (past) {
      return Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.screenMargin,
          vertical: 2,
        ),
        child: row,
      );
    }
    return Dismissible(
      key: ValueKey('qd-${item.id}-$index'),
      direction: DismissDirection.endToStart,
      onDismissed: (_) {
        AppHaptics.light();
        final removed = item;
        onRemove(removed);
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text('Removed "${removed.title}" from queue'),
              action: SnackBarAction(
                label: 'Undo',
                onPressed: () {
                  if (Get.isRegistered<PlayerController>()) {
                    Get.find<PlayerController>().addToQueue(
                      removed.id,
                      title: removed.title,
                      artist: removed.artist,
                      thumbnail: removed.artUri?.toString(),
                      duration: removed.duration,
                    );
                  }
                },
              ),
            ),
          );
      },
      background: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.screenMargin,
          vertical: 3,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Container(
            alignment: Alignment.centerRight,
            padding: const EdgeInsets.only(right: 22),
            color: cs.errorContainer,
            child: Icon(Icons.remove_circle_outline_rounded,
                color: cs.onErrorContainer),
          ),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.screenMargin,
          vertical: 3,
        ),
        child: Material(
          color: cs.surfaceContainerLow,
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
          child: row,
        ),
      ),
    );
  }
}

/// Rotating 9-lobed cookie-masked thumbnail for the currently playing queue row.
/// Only the border rotates while playing; artwork stays upright.
class _QueueCookieThumb extends StatefulWidget {
  final String imageUrl;
  final double size;
  const _QueueCookieThumb({required this.imageUrl, required this.size});

  @override
  State<_QueueCookieThumb> createState() => _QueueCookieThumbState();
}

class _QueueCookieThumbState extends State<_QueueCookieThumb>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 12),
  );
  Worker? _stateWorker;

  @override
  void initState() {
    super.initState();
    final pc = Get.find<PlayerController>();
    _stateWorker = ever<PlayButtonState>(pc.buttonState, _syncSpin);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncSpin(Get.find<PlayerController>().buttonState.value);
  }

  void _syncSpin(PlayButtonState state) {
    final reduce =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (state == PlayButtonState.playing && !reduce) {
      if (!_spin.isAnimating) _spin.repeat();
    } else {
      if (_spin.isAnimating) _spin.stop();
    }
  }

  @override
  void dispose() {
    _stateWorker?.dispose();
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ClipPath(
      clipper: _QueueCookieClipper(rotation: _spin),
      child: ArtImage(
        url: widget.imageUrl,
        size: widget.size,
        radius: 0,
      ),
    );
  }
}

class _QueueCookieClipper extends CustomClipper<Path> {
  final Animation<double> rotation;
  _QueueCookieClipper({required this.rotation}) : super(reclip: rotation);

  static const int _lobes = 9;
  static const int _steps = 72;

  @override
  Path getClip(Size size) {
    final path = Path();
    final cx = size.width / 2;
    final cy = size.height / 2;
    final outer = math.min(cx, cy);
    final inner = outer * 0.90;
    final phase = rotation.value * 2 * math.pi;
    for (var i = 0; i <= _steps; i++) {
      final t = (i / _steps) * 2 * math.pi;
      final r = inner +
          (outer - inner) * (0.5 + 0.5 * math.cos(_lobes * (t - phase)));
      final x = cx + r * math.cos(t);
      final y = cy + r * math.sin(t);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    return path..close();
  }

  @override
  bool shouldReclip(covariant _QueueCookieClipper oldClipper) =>
      oldClipper.rotation != rotation;
}

/// "Previously played · N" — collapsed by default; tap to reveal the songs
/// before the current one (tap a row to jump back to it).
class _EqualizerBars extends StatefulWidget {
  final bool playing;
  final Color color;

  const _EqualizerBars({required this.playing, required this.color});

  @override
  State<_EqualizerBars> createState() => _EqualizerBarsState();
}

class _EqualizerBarsState extends State<_EqualizerBars>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant _EqualizerBars oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    final active = widget.playing &&
        TickerMode.valuesOf(context).enabled &&
        !MediaQuery.disableAnimationsOf(context);
    if (active) {
      if (!_ctrl.isAnimating) _ctrl.repeat();
    } else {
      if (_ctrl.isAnimating) _ctrl.stop();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    return SizedBox(
      width: 22,
      height: 20,
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (_, __) {
          final t = _ctrl.value * 2 * math.pi;
          double barH(double phase, double staticH) {
            if (!widget.playing || reducedMotion) return staticH;
            return 5 + ((math.sin(t + phase) + 1) * 0.5) * 12;
          }

          return Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              _bar(barH(0.0, 7)),
              const SizedBox(width: 3),
              _bar(barH(2.1, 14)),
              const SizedBox(width: 3),
              _bar(barH(4.2, 10)),
            ],
          );
        },
      ),
    );
  }

  Widget _bar(double h) => Container(
        width: 3.5,
        height: h,
        decoration: BoxDecoration(
          color: widget.color,
          borderRadius: BorderRadius.circular(2),
        ),
      );
}

class _PreviouslyPlayed extends StatefulWidget {
  final int count;
  final List<Widget> rows;
  const _PreviouslyPlayed({required this.count, required this.rows});

  @override
  State<_PreviouslyPlayed> createState() => _PreviouslyPlayedState();
}

class _PreviouslyPlayedState extends State<_PreviouslyPlayed> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.screenMargin, 24, AppSpacing.screenMargin, 8),
          child: Semantics(
            button: true,
            expanded: _open,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                AppHaptics.selection();
                setState(() => _open = !_open);
              },
              child: Container(
                height: 56,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text('Previously played · ${widget.count}',
                          style: Theme.of(context)
                              .textTheme
                              .bodyLarge
                              ?.copyWith(
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant,
                                fontSize: 15,
                              )),
                    ),
                    AnimatedRotation(
                      turns: _open ? 0.5 : 0,
                      duration: const Duration(milliseconds: 200),
                      child: Icon(Icons.keyboard_arrow_down_rounded,
                          color: Theme.of(context)
                              .colorScheme
                              .onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: _open
              ? Column(children: widget.rows)
              : const SizedBox(width: double.infinity),
        ),
      ],
    );
  }
}
