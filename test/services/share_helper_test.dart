import 'package:flutter_test/flutter_test.dart';
import 'package:ember/services/share_helper.dart';

void main() {
  group('ShareHelper', () {
    test('formats song with artist and YouTube Music link', () {
      final text = ShareHelper.formatSong(
        videoId: 'dQw4w9WgXcQ',
        title: 'Never Gonna Give You Up',
        artist: 'Rick Astley',
      );
      expect(
        text,
        'Never Gonna Give You Up — Rick Astley\nhttps://music.youtube.com/watch?v=dQw4w9WgXcQ',
      );
    });

    test('formats song without artist cleanly', () {
      final text = ShareHelper.formatSong(
        videoId: 'abc123',
        title: 'Instrumental',
      );
      expect(
        text,
        'Instrumental\nhttps://music.youtube.com/watch?v=abc123',
      );
    });

    test('formats playlist with link and track count', () {
      final text = ShareHelper.formatPlaylist(
        title: 'Road Trip',
        playlistId: 'PL12345',
        trackCount: 24,
      );
      expect(
        text,
        'Road Trip (24 tracks)\nhttps://music.youtube.com/playlist?list=PL12345',
      );
    });
  });
}
