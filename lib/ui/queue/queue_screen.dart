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

  const QueueView({
    super.key,
    this.controller,
    this.bottomPadding = 24,
    this.afterNowPlaying,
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
      padding: EdgeInsets.fromLTRB(AppSpacing.screenMargin, first ? 8 : 24,
          AppSpacing.screenMargin, 8),
      child: Text(
        text.toUpperCase(),
        style: theme.textTheme.labelMedium?.copyWith(
          color: cs.onSurfaceVariant,
          letterSpacing: 1.1,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _tile(BuildContext context, int index,
      {bool isCurrent = false, bool past = false, int? dragIndex}) {
    final item = queue[index];
    final cs = Theme.of(context).colorScheme;
    final tile = TrackTile(
      key: ValueKey('q-${item.id}-$index'),
      imageUrl: sizedThumb(item.artUri?.toString(), ThumbnailSize.tile),
      title: item.title,
      subtitle: item.artist ?? '',
      active: isCurrent,
      trailing: isCurrent
          ? Obx(() => _EqualizerBars(
                playing: Get.find<PlayerController>().buttonState.value ==
                    PlayButtonState.playing,
                color: cs.primary,
              ))
          : past
              ? null
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Remove from queue',
                      visualDensity: VisualDensity.compact,
                      icon: Icon(Icons.close_rounded,
                          color: cs.onSurfaceVariant, size: 18),
                      onPressed: () {
                        AppHaptics.light();
                        onRemove(item);
                      },
                    ),
                    if (dragIndex != null)
                      ReorderableDragStartListener(
                        index: dragIndex,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(2, 8, 4, 8),
                          child: Icon(
                            Icons.drag_handle_rounded,
                            color: cs.onSurfaceVariant.withValues(alpha: 0.72),
                            size: 20,
                          ),
                        ),
                      ),
                  ],
                ),
      onTap: () => onJump(index),
      onLongPress: () => showTrackActionsSheet(
        context,
        videoId: item.id,
        title: item.title,
        artist: item.artist ?? '',
        thumbnail: item.artUri?.toString() ?? '',
        duration: item.duration,
      ),
    );

    if (isCurrent) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: cs.surfaceContainer,
            borderRadius: BorderRadius.circular(18),
          ),
          child: tile,
        ),
      );
    }

    // The current song can't be swiped away, and history stays put; upcoming
    // rows swipe left to remove.
    if (past) return tile;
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
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: AppSpacing.screenMargin + 6),
        color: Theme.of(context).colorScheme.errorContainer,
        child: Icon(Icons.remove_circle_outline_rounded,
            color: Theme.of(context).colorScheme.onErrorContainer),
      ),
      child: tile,
    );
  }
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
