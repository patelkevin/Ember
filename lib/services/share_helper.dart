// services/share_helper.dart
//
// Builds shareable text messages for songs and playlists (using share_plus).

import 'package:share_plus/share_plus.dart';

class ShareHelper {
  /// Formats a song share string with title, artist, and YouTube Music link.
  static String formatSong({
    required String videoId,
    required String title,
    String? artist,
  }) {
    final cleanArtist = artist?.trim() ?? '';
    final header = cleanArtist.isNotEmpty ? '$title — $cleanArtist' : title;
    final url = 'https://music.youtube.com/watch?v=$videoId';
    return '$header\n$url';
  }

  /// Formats a playlist share string with title and optional link/count.
  static String formatPlaylist({
    required String title,
    String? playlistId,
    int? trackCount,
  }) {
    final suffix = (trackCount != null && trackCount > 0)
        ? ' ($trackCount tracks)'
        : '';
    if (playlistId != null && playlistId.isNotEmpty) {
      return '$title$suffix\nhttps://music.youtube.com/playlist?list=$playlistId';
    }
    return '$title$suffix';
  }

  static Future<void> shareSong({
    required String videoId,
    required String title,
    String? artist,
  }) =>
      Share.share(formatSong(videoId: videoId, title: title, artist: artist));

  static Future<void> sharePlaylist({
    required String title,
    String? playlistId,
    int? trackCount,
  }) =>
      Share.share(
        formatPlaylist(
          title: title,
          playlistId: playlistId,
          trackCount: trackCount,
        ),
      );

  static Future<void> shareLyricLine({
    required String line,
    required String title,
    String? artist,
  }) {
    final cleanArtist = artist?.trim() ?? '';
    final attribution =
        cleanArtist.isNotEmpty ? '— $title, $cleanArtist' : '— $title';
    return Share.share('“${line.trim()}”\n$attribution');
  }
}
