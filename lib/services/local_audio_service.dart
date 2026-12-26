// services/local_audio_service.dart
//
// Paged MediaStore scanner for music stored locally on the device.
// Uses the `com.ember/local_audio` MethodChannel (MainActivity.kt).
// Zero network access, zero uploads, zero tracking.

import 'dart:io' show Platform;

import 'package:flutter/services.dart';

class LocalAudioTrack {
  const LocalAudioTrack({
    required this.id,
    required this.title,
    required this.artist,
    required this.album,
    required this.durationMs,
    required this.uri,
  });

  final String id;
  final String title;
  final String artist;
  final String album;
  final int durationMs;
  final String uri;

  factory LocalAudioTrack.fromMap(Map<Object?, Object?> m) {
    final rawArtist = (m['artist'] as String? ?? '').trim();
    final rawAlbum = (m['album'] as String? ?? '').trim();
    return LocalAudioTrack(
      id: (m['id'] ?? '').toString(),
      title: (m['title'] as String? ?? 'Unknown title').trim(),
      artist: rawArtist.isEmpty || rawArtist == '<unknown>'
          ? 'Unknown artist'
          : rawArtist,
      album: rawAlbum.isEmpty || rawAlbum == '<unknown>'
          ? 'Unknown album'
          : rawAlbum,
      durationMs: (m['durationMs'] as num?)?.toInt() ?? 0,
      uri: (m['uri'] as String? ?? '').trim(),
    );
  }
}

class LocalAudioService {
  static const _channel = MethodChannel('com.ember/local_audio');

  static Future<bool> hasPermission() async {
    if (!Platform.isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('hasPermission') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> requestPermission() async {
    if (!Platform.isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('requestPermission') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Queries a single page of local audio tracks from MediaStore.
  static Future<List<LocalAudioTrack>> fetchPage({
    int offset = 0,
    int limit = 100,
  }) async {
    if (!Platform.isAndroid) return const [];
    try {
      final raw = await _channel.invokeMethod<List<Object?>>(
        'querySongs',
        {'offset': offset, 'limit': limit},
      );
      if (raw == null) return const [];
      return raw
          .whereType<Map<Object?, Object?>>()
          .map(LocalAudioTrack.fromMap)
          .where((t) => t.uri.isNotEmpty)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  /// Groups tracks by album name (sorted alphabetically).
  static Map<String, List<LocalAudioTrack>> groupByAlbum(
    List<LocalAudioTrack> tracks,
  ) {
    final map = <String, List<LocalAudioTrack>>{};
    for (final t in tracks) {
      map.putIfAbsent(t.album, () => <LocalAudioTrack>[]).add(t);
    }
    final keys = map.keys.toList()..sort();
    return {for (final k in keys) k: map[k]!};
  }

  /// Groups tracks by artist name (sorted alphabetically).
  static Map<String, List<LocalAudioTrack>> groupByArtist(
    List<LocalAudioTrack> tracks,
  ) {
    final map = <String, List<LocalAudioTrack>>{};
    for (final t in tracks) {
      map.putIfAbsent(t.artist, () => <LocalAudioTrack>[]).add(t);
    }
    final keys = map.keys.toList()..sort();
    return {for (final k in keys) k: map[k]!};
  }
}
