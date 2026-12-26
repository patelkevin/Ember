// ui/widgets/track_actions.dart
//
// Shared "song actions" bottom sheet — the single place the queue actions
// (Play next / Add to queue) and Add-to-playlist live, so every song row across
// the app (search, playlist, album, liked, downloads, queue, home) opens the
// same menu on long-press. Routes to PlayerController.playNext /
// addToUserQueue — neither interrupts the current track.

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../controllers/player_controller.dart';
import '../../services/thumb_util.dart';
import '../app_theme.dart';
import '../artist/artist_screen.dart';
import '../now_playing/now_playing_screen.dart' show showAddToPlaylistSheet;
import '../theme/glass.dart';
import '../ui_helpers.dart';

/// Wraps a song row so swiping it RIGHT adds the track to the user queue. The
/// row springs back — it's an action, not a dismissal — and never interrupts
/// what's playing. Use across song lists (search, playlist, liked, album,
/// downloads) for one consistent gesture; pair with a long-press →
/// [showTrackActionsSheet] for the full menu.
class SwipeToQueue extends StatelessWidget {
  final String videoId;
  final String title;
  final String artist;
  final String thumbnail;
  final Duration? duration;

  /// A value unique within the list (usually the item index) so the underlying
  /// Dismissible gets a stable, collision-free key even if a song repeats.
  final Object slot;
  final Widget child;

  const SwipeToQueue({
    super.key,
    required this.videoId,
    required this.title,
    required this.artist,
    required this.thumbnail,
    required this.slot,
    required this.child,
    this.duration,
  });

  @override
  Widget build(BuildContext context) {
    return Dismissible(
      key: ValueKey('swq-$videoId-$slot'),
      direction: DismissDirection.startToEnd,
      confirmDismiss: (_) async {
        AppHaptics.medium();
        Get.find<PlayerController>().addToUserQueue(videoId,
            title: title,
            artist: artist,
            thumbnail: thumbnail,
            duration: duration);
        final cs = Theme.of(context).colorScheme;
        Get.snackbar('Added to queue', '“${prettyTitle(title)}” added',
            snackPosition: SnackPosition.BOTTOM,
            backgroundColor: cs.surfaceContainerHigh,
            colorText: cs.onSurface,
            duration: const Duration(seconds: 2));
        return false; // keep the row — this is an action, not a removal
      },
      background: const _QueueSwipeBg(),
      child: child,
    );
  }
}

/// The accent reveal shown behind a row while it's swiped right to enqueue.
class _QueueSwipeBg extends StatelessWidget {
  const _QueueSwipeBg();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Container(
      alignment: Alignment.centerLeft,
      padding: const EdgeInsets.only(left: AppSpacing.screenMargin + 6),
      color: cs.primary.withValues(alpha: 0.18),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.queue_music_rounded, color: cs.primary),
          const SizedBox(width: 8),
          Text('Add to queue',
              style: theme.textTheme.labelLarge
                  ?.copyWith(color: cs.primary, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

/// Opens the actions sheet for a single track. All fields mirror what the
/// play/enqueue APIs need; [duration] is optional.
void showTrackActionsSheet(
  BuildContext context, {
  required String videoId,
  required String title,
  required String artist,
  required String thumbnail,
  Duration? duration,
}) {
  final pc = Get.find<PlayerController>();
  final theme = Theme.of(context);
  final cs = theme.colorScheme;

  void toast(String heading, String body) => Get.snackbar(
        heading,
        body,
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: cs.surfaceContainerHigh,
        colorText: cs.onSurface,
        duration: const Duration(seconds: 2),
      );

  showModalBottomSheet(
    context: context,
    backgroundColor: Colors.transparent,
    // isScrollControlled is required: without it the sheet is capped at 9/16 of
    // the screen height (Flutter's _defaultScrollControlDisabledMaxHeightRatio)
    // and a Column that exceeds it is clipped with no way to scroll — which is
    // what cut off the bottom actions.
    isScrollControlled: true,
    builder: (sheetCtx) => Theme(
      data: theme,
      child: GlassContainer(
        radius: AppRadius.xl,
        fill: cs.surfaceContainerHigh.withValues(alpha: 0.92),
        padding: const EdgeInsets.fromLTRB(8, 12, 8, 8),
        // Never taller than 85% of the screen, and scrollable past that, so long
        // titles or a future extra action can't push anything out of reach.
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(sheetCtx).size.height * 0.85,
          ),
          // Bottom safe-area padding keeps the last row clear of the gesture bar.
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SheetHandle(),
                  const SizedBox(height: 8),
                  // Track header
                  ListTile(
                    leading: ClipRRect(
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                      child: Container(
                        width: 46,
                        height: 46,
                        color: cs.surfaceContainerHighest,
                        child: thumbnail.isEmpty
                            ? Icon(Icons.music_note_rounded,
                                color: cs.onSurfaceVariant)
                            : Image.network(
                                sizedThumb(thumbnail, ThumbnailSize.tile),
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) => Icon(
                                    Icons.music_note_rounded,
                                    color: cs.onSurfaceVariant)),
                      ),
                    ),
                    title: Text(prettyTitle(title),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(
                            color: cs.onSurface,
                            fontSize: 15,
                            fontWeight: FontWeight.w600)),
                    subtitle: Text(prettyTitle(artist),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant, fontSize: 13)),
                  ),
                  Divider(height: 8, color: cs.outlineVariant),
                  ListTile(
                    leading: Icon(Icons.playlist_play_rounded,
                        color: cs.onSurface),
                    title: Text('Play next',
                        style: theme.textTheme.bodyLarge
                            ?.copyWith(color: cs.onSurface, fontSize: 15)),
                    onTap: () {
                      Navigator.pop(sheetCtx);
                      pc.playNext(videoId,
                          title: title,
                          artist: artist,
                          thumbnail: thumbnail,
                          duration: duration);
                      toast('Playing next', '“${prettyTitle(title)}” is up next');
                    },
                  ),
                  ListTile(
                    leading: Icon(Icons.queue_music_rounded,
                        color: cs.onSurface),
                    title: Text('Add to queue',
                        style: theme.textTheme.bodyLarge
                            ?.copyWith(color: cs.onSurface, fontSize: 15)),
                    onTap: () {
                      Navigator.pop(sheetCtx);
                      pc.addToUserQueue(videoId,
                          title: title,
                          artist: artist,
                          thumbnail: thumbnail,
                          duration: duration);
                      toast('Added to queue', '“${prettyTitle(title)}” added');
                    },
                  ),
                  ListTile(
                    leading: Icon(Icons.playlist_add_rounded,
                        color: cs.onSurface),
                    title: Text('Add to playlist',
                        style: theme.textTheme.bodyLarge
                            ?.copyWith(color: cs.onSurface, fontSize: 15)),
                    onTap: () {
                      Navigator.pop(sheetCtx);
                      showAddToPlaylistSheet(
                        context,
                        MediaItem(
                          id: videoId,
                          title: title,
                          artist: artist,
                          artUri: thumbnail.isNotEmpty
                              ? Uri.tryParse(thumbnail)
                              : null,
                          duration: duration,
                          extras: {'url': ''},
                        ),
                      );
                    },
                  ),
                  if (artist.trim().isNotEmpty)
                    ListTile(
                      leading: Icon(Icons.person_outline_rounded,
                          color: cs.onSurface),
                      title: Text('Go to artist',
                          style: theme.textTheme.bodyLarge
                              ?.copyWith(color: cs.onSurface, fontSize: 15)),
                      onTap: () {
                        final primaryArtist =
                            prettyTitle(artist).split(',').first.trim();
                        Navigator.pop(sheetCtx);
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => ArtistScreen(
                              name: primaryArtist.isEmpty
                                  ? artist.trim()
                                  : primaryArtist,
                              heroImageUrl: thumbnail,
                            ),
                          ),
                        );
                      },
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
