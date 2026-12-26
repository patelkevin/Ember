import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:ember/services/library_service.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('ember_lib_reorder_');
    Hive.init(tempDir.path);
    await Hive.openBox('LibraryBox');
  });

  tearDown(() async {
    await Hive.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  LibraryTrack track(String id) => LibraryTrack(
        videoId: id,
        title: 'Title $id',
        artist: 'Artist $id',
        thumbnail: '',
        duration: '3:00',
        addedAt: DateTime(2026),
      );

  // Matches the exact conversion used by SliverReorderableList.onReorderItem.
  int toRawNew(int oldIndex, int newIndex) =>
      newIndex > oldIndex ? newIndex + 1 : newIndex;

  test('reorderLiked moves tracks down and up accurately', () {
    for (final id in ['A', 'B', 'C', 'D']) {
      LibraryService.toggleLike(track(id));
    }
    // toggleLike inserts at front -> [D, C, B, A]
    expect(LibraryService.getLiked().map((t) => t.videoId).toList(),
        ['D', 'C', 'B', 'A']);

    // Move index 0 ('D') down to index 2 -> [C, B, D, A]
    LibraryService.reorderLiked(0, toRawNew(0, 2));
    expect(LibraryService.getLiked().map((t) => t.videoId).toList(),
        ['C', 'B', 'D', 'A']);

    // Move index 3 ('A') up to index 1 -> [C, A, B, D]
    LibraryService.reorderLiked(3, toRawNew(3, 1));
    expect(LibraryService.getLiked().map((t) => t.videoId).toList(),
        ['C', 'A', 'B', 'D']);
  });

  test('reorderPlaylistTracks moves tracks down and up accurately', () {
    final pl = LibraryService.createPlaylist('Mix');
    for (final id in ['1', '2', '3', '4']) {
      LibraryService.addTrackToPlaylist(pl.id, track(id));
    }
    List<String> ids() => LibraryService.getPlaylists()
        .firstWhere((p) => p.id == pl.id)
        .tracks
        .map((t) => t.videoId)
        .toList();

    expect(ids(), ['1', '2', '3', '4']);
    // Move index 1 ('2') down to index 3 -> ['1', '3', '4', '2']
    LibraryService.reorderPlaylistTracks(pl.id, 1, toRawNew(1, 3));
    expect(ids(), ['1', '3', '4', '2']);
    // Move index 2 ('4') up to index 0 -> ['4', '1', '3', '2']
    LibraryService.reorderPlaylistTracks(pl.id, 2, toRawNew(2, 0));
    expect(ids(), ['4', '1', '3', '2']);
  });
}
