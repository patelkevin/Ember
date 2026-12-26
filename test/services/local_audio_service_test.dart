import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ember/services/local_audio_service.dart';
import 'package:ember/ui/library/local_music_screen.dart';

void main() {
  const sample = [
    LocalAudioTrack(
      id: '1',
      title: 'Track A',
      artist: 'Artist 1',
      album: 'Album X',
      durationMs: 180000,
      uri: 'content://media/1',
    ),
    LocalAudioTrack(
      id: '2',
      title: 'Track B',
      artist: 'Artist 1',
      album: 'Album Y',
      durationMs: 210000,
      uri: 'content://media/2',
    ),
  ];

  test('LocalAudioTrack.fromMap normalizes unknown artist/album', () {
    final t = LocalAudioTrack.fromMap({
      'id': 9,
      'title': 'Song',
      'artist': '<unknown>',
      'album': '',
      'durationMs': 123000,
      'uri': 'content://media/9',
    });
    expect(t.artist, 'Unknown artist');
    expect(t.album, 'Unknown album');
    expect(t.id, '9');
  });

  test('groupByAlbum and groupByArtist group deterministically', () {
    final albums = LocalAudioService.groupByAlbum(sample);
    final artists = LocalAudioService.groupByArtist(sample);
    expect(albums.keys.toList(), ['Album X', 'Album Y']);
    expect(artists['Artist 1']!.length, 2);
  });

  testWidgets('LocalMusicScreen shows denied state cleanly', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: LocalMusicScreen(initialGranted: false),
      ),
    );
    expect(find.text('Audio permission denied'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
  });

  testWidgets('LocalMusicScreen shows empty state cleanly', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: LocalMusicScreen(initialGranted: true, initialTracks: []),
      ),
    );
    expect(
      find.text('No local music files found on this device.'),
      findsOneWidget,
    );
  });

  testWidgets('LocalMusicScreen renders Songs, Albums, Artists tabs',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: LocalMusicScreen(initialGranted: true, initialTracks: sample),
      ),
    );
    expect(find.text('Songs'), findsOneWidget);
    expect(find.text('Albums'), findsOneWidget);
    expect(find.text('Artists'), findsOneWidget);
    expect(find.text('Track A'), findsOneWidget);
  });
}
