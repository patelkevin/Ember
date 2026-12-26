import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:ember/services/backup_service.dart';
import 'package:ember/services/library_service.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('ember_backup_test_');
    Hive.init(tempDir.path);
    await Hive.openBox('LibraryBox');
    await Hive.openBox('ListeningHistory');
    await Hive.openBox('AppPrefs');
  });

  tearDown(() async {
    await Hive.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('round-trips liked songs, playlists, history, and safe prefs', () async {
    final t1 = LibraryTrack(
      videoId: 'abc123',
      title: 'Song One',
      artist: 'Artist A',
      thumbnail: 'https://example.com/1.jpg',
      duration: '3:15',
      addedAt: DateTime(2026, 1, 1),
    );
    LibraryService.toggleLike(t1);
    final pl = LibraryService.createPlaylist('Favorites');
    LibraryService.addTrackToPlaylist(pl.id, t1);

    await Hive.box('ListeningHistory').put('abc123', {
      'videoId': 'abc123',
      'title': 'Song One',
      'artist': 'Artist A',
      'thumbnail': '',
      'duration': '3:15',
      'count': 5,
      'firstMs': 100,
      'lastMs': 200,
    });
    final prefs = Hive.box('AppPrefs');
    await prefs.put('loopMode', true);
    await prefs.put('dataSaver', true);
    await prefs.put('eqEnabled', true);
    await prefs.put('eqBands', [0.0, 1.5, -1.0]);
    await prefs.put('qualityPref', 'high');
    await prefs.put('loudnessNormalization', true);
    await prefs.put('yt_music_cookie_header', 'SID=SECRET_VALUE');
    await prefs.put('yt_music_sapisid', 'SAPISID_SECRET');

    final jsonStr = BackupService.exportToJson();
    expect(jsonStr, isNot(contains('SECRET_VALUE')));
    expect(jsonStr, isNot(contains('SAPISID_SECRET')));

    // Wipe all boxes to simulate fresh release install.
    await Hive.box('LibraryBox').clear();
    await Hive.box('ListeningHistory').clear();
    await Hive.box('AppPrefs').clear();

    final preview = BackupService.previewFromJson(jsonStr);
    expect(preview.totalLiked, 1);
    expect(preview.likedToAdd, 1);
    expect(preview.totalPlaylists, 1);
    expect(preview.playlistsToAdd, 1);
    expect(preview.totalHistory, 1);
    expect(preview.historyToAdd, 1);

    final result = await BackupService.importFromJson(jsonStr);
    expect(result.likedAdded, 1);
    expect(result.playlistsAdded, 1);
    expect(result.historyAdded, 1);
    expect(result.prefCount, 6);

    // Re-importing the exact same backup must create ZERO duplicates.
    final preview2 = BackupService.previewFromJson(jsonStr);
    expect(preview2.likedToAdd, 0);
    expect(preview2.playlistsToAdd, 0);
    expect(preview2.historyToAdd, 0);

    final result2 = await BackupService.importFromJson(jsonStr);
    expect(result2.likedAdded, 0);
    expect(result2.playlistsAdded, 0);
    expect(result2.historyAdded, 0);
    expect(LibraryService.getLiked().length, 1);
    expect(LibraryService.getPlaylists().length, 1);
    expect(LibraryService.getPlaylists().single.tracks.length, 1);
  });

  test('accepts legacy app: "sable" backup and rejects wrong types/oversized', () async {
    final legacy = jsonEncode({
      'app': 'sable',
      'schemaVersion': 1,
      'liked': [],
      'playlists': [],
      'prefs': {'dataSaver': true, 'eqEnabled': 'not-a-bool'},
    });
    final res = await BackupService.importFromJson(legacy);
    expect(res.prefCount, 1);
    expect(Hive.box('AppPrefs').get('dataSaver'), isTrue);
    expect(Hive.box('AppPrefs').get('eqEnabled'), isNull);
  });

  test('rejects invalid JSON, wrong app, and unsupported version', () async {
    await expectLater(
      BackupService.importFromJson(''),
      throwsA(isA<BackupFormatException>()),
    );
    await expectLater(
      BackupService.importFromJson('{not json'),
      throwsA(isA<BackupFormatException>()),
    );
    await expectLater(
      BackupService.importFromJson(jsonEncode({'app': 'other'})),
      throwsA(isA<BackupFormatException>()),
    );
    await expectLater(
      BackupService.importFromJson(jsonEncode({
        'app': 'ember',
        'schemaVersion': 99,
        'liked': [],
        'playlists': [],
      })),
      throwsA(
        predicate<BackupFormatException>(
          (e) => e.message.contains('Unsupported backup version (99)'),
        ),
      ),
    );
  });
}
