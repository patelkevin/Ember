// ui/history/history_screen.dart
//
// Shows the last 50 played songs from local ListeningHistoryService, with
// tap-to-play, swipe-to-queue, long-press actions, and a docked mini player.

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../controllers/player_controller.dart';
import '../../services/listening_history_service.dart';
import '../../services/thumb_util.dart';
import '../app_theme.dart';
import '../ui_helpers.dart';
import '../widgets/common_widgets.dart';
import '../widgets/mini_player.dart';
import '../widgets/track_actions.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  String _relativeTime(int lastMs) {
    final diff = DateTime.now()
        .difference(DateTime.fromMillisecondsSinceEpoch(lastMs));
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    return '${(diff.inDays / 7).floor()}w ago';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final pc = Get.find<PlayerController>();
    final items = ListeningHistoryService.recent(limit: 50);

    return Scaffold(
      backgroundColor: cs.surface,
      appBar: AppBar(
        backgroundColor: cs.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        toolbarHeight: 68,
        title: Text(
          'History',
          style: theme.textTheme.headlineSmall?.copyWith(
            color: cs.onSurface,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.3,
          ),
        ),
        actions: [
          if (items.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: TextButton(
                style: TextButton.styleFrom(foregroundColor: cs.secondary),
                onPressed: () async {
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      backgroundColor: cs.surfaceContainerHigh,
                      title: const Text('Clear history?'),
                      content: const Text(
                        'Removes your recently played songs list on this device.',
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(ctx, false),
                          child: const Text('Cancel'),
                        ),
                        TextButton(
                          onPressed: () => Navigator.pop(ctx, true),
                          child: const Text('Clear'),
                        ),
                      ],
                    ),
                  );
                  if (ok == true) {
                    ListeningHistoryService.clear();
                    if (mounted) setState(() {});
                  }
                },
                child: const Text('Clear'),
              ),
            ),
        ],
      ),
      body: ScreenWithMiniPlayer(
        reserveSpace: true,
        child: items.isEmpty
            ? const EmptyState(
                icon: Icons.history_rounded,
                title: 'No listening history yet',
                message: 'Songs you play will show up here.',
              )
            : ListView.builder(
                padding: const EdgeInsets.fromLTRB(0, 8, 0, 24),
                itemCount: items.length,
                itemBuilder: (_, i) {
                  final e = items[i];
                  return SwipeToQueue(
                    slot: i,
                    videoId: e.videoId,
                    title: e.title,
                    artist: e.artist,
                    thumbnail: e.thumbnail,
                    child: TrackTile(
                      imageUrl: sizedThumb(e.thumbnail, ThumbnailSize.tile),
                      title: e.title,
                      subtitle: e.artist,
                      trailingText: _relativeTime(e.lastMs),
                      onTap: () {
                        AppHaptics.light();
                        pc.playWithRecommendations(
                          e.videoId,
                          title: e.title,
                          artist: e.artist,
                          thumbnail: e.thumbnail,
                        );
                      },
                      onLongPress: () => showTrackActionsSheet(
                        context,
                        videoId: e.videoId,
                        title: e.title,
                        artist: e.artist,
                        thumbnail: e.thumbnail,
                      ),
                    ),
                  );
                },
              ),
      ),
    );
  }
}
