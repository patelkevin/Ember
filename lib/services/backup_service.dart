// services/backup_service.dart
//
// Exports and imports local user data (liked songs, playlists, listening
// history, and safe non-sensitive settings) as a single versioned JSON file.
// NEVER reads from FlutterSecureStorage and NEVER includes YouTube cookies,
// tokens, or auth credentials.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:hive/hive.dart';
import 'package:path_provider/path_provider.dart';

class BackupFormatException implements Exception {
  final String message;
  const BackupFormatException(this.message);

  @override
  String toString() => message;
}

class BackupPreview {
  final int totalLiked;
  final int likedToAdd;
  final int totalPlaylists;
  final int playlistsToAdd;
  final int totalHistory;
  final int historyToAdd;
  final int prefCount;
  final Map<String, dynamic> data;

  const BackupPreview({
    required this.totalLiked,
    required this.likedToAdd,
    required this.totalPlaylists,
    required this.playlistsToAdd,
    required this.totalHistory,
    required this.historyToAdd,
    required this.prefCount,
    required this.data,
  });

  String get confirmationSummary =>
      'Found $totalPlaylists playlists ($playlistsToAdd new), '
      '$totalLiked liked songs ($likedToAdd new), '
      '$totalHistory history entries ($historyToAdd new), '
      'and $prefCount settings.\n\n'
      'Existing items are kept and duplicates are skipped.';
}

class BackupImportResult {
  final int likedAdded;
  final int playlistsAdded;
  final int historyAdded;
  final int prefCount;

  const BackupImportResult({
    required this.likedAdded,
    required this.playlistsAdded,
    required this.historyAdded,
    required this.prefCount,
  });

  String get summary =>
      'Added $playlistsAdded playlists, $likedAdded liked songs, '
      '$historyAdded history entries, and restored $prefCount settings.';
}

class BackupService {
  BackupService._();

  static const String appId = 'ember';
  static const Set<String> acceptedAppIds = <String>{'ember', 'sable'};
  static const int currentSchemaVersion = 1;
  static const int maxBackupBytes = 10 * 1024 * 1024; // 10 MiB
  static const String defaultFileName = 'ember_backup_v1.json';
  static const MethodChannel _pickerChannel =
      MethodChannel('com.ember/backup_picker');

  /// Strict allowlist of non-sensitive AppPrefs keys safe to export/import.
  /// Credentials, cookies, tokens, and session URLs are excluded by design.
  static const List<String> allowedPrefKeys = <String>[
    'loopMode',
    'shuffleMode',
    'qualityPref',
    'dataSaver',
    'bufferSize',
    'eqEnabled',
    'eqBands',
    'loudnessNormalization',
    'searchHistory',
  ];

  /// Opens the native Android document picker (ACTION_OPEN_DOCUMENT) and
  /// returns the selected file's UTF-8 text, or `null` if cancelled.
  static Future<String?> pickBackupJson() =>
      _pickerChannel.invokeMethod<String>('pickBackupJson');

  /// Builds the backup JSON map from local Hive boxes.
  static Map<String, dynamic> buildBackupMap() {
    final libraryBox = Hive.box('LibraryBox');
    final historyBox = Hive.box('ListeningHistory');
    final prefsBox = Hive.box('AppPrefs');

    final likedRaw = libraryBox.get('liked', defaultValue: const []) as List;
    final playlistsRaw =
        libraryBox.get('playlists', defaultValue: const []) as List;

    final liked = likedRaw
        .whereType<Map>()
        .map((m) => _normalizeMap(m))
        .toList(growable: false);
    final playlists = playlistsRaw
        .whereType<Map>()
        .map((m) => _normalizeMap(m))
        .toList(growable: false);

    final history = <String, dynamic>{};
    for (final key in historyBox.keys) {
      final val = historyBox.get(key);
      if (val is Map) {
        history[key.toString()] = _normalizeMap(val);
      }
    }

    final prefs = <String, dynamic>{};
    for (final key in allowedPrefKeys) {
      if (prefsBox.containsKey(key)) {
        final v = prefsBox.get(key);
        if (v is num || v is bool || v is String || v is List) {
          prefs[key] = _normalizeJsonValue(v);
        }
      }
    }

    return <String, dynamic>{
      'app': appId,
      'schemaVersion': currentSchemaVersion,
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
      'liked': liked,
      'playlists': playlists,
      'history': history,
      'prefs': prefs,
    };
  }

  /// Serializes the current local library to formatted JSON.
  static String exportToJson() =>
      const JsonEncoder.withIndent('  ').convert(buildBackupMap());

  /// Writes the backup JSON to a temporary file suitable for sharing.
  static Future<File> writeExportFile({Directory? dir}) async {
    final targetDir = dir ?? await getTemporaryDirectory();
    if (!await targetDir.exists()) {
      await targetDir.create(recursive: true);
    }
    final file =
        File('${targetDir.path}${Platform.pathSeparator}$defaultFileName');
    await file.writeAsString(exportToJson(), flush: true);
    return file;
  }

  /// Validates [rawJson] and calculates how many new items would be added
  /// without modifying any Hive boxes.
  static BackupPreview previewFromJson(String rawJson) {
    final decoded = _validateAndParse(rawJson);

    final libraryBox = Hive.box('LibraryBox');
    final existingLikedIds =
        ((libraryBox.get('liked', defaultValue: const []) as List)
                .whereType<Map>()
                .map((m) => (m['videoId'] ?? '').toString())
                .where((id) => id.isNotEmpty))
            .toSet();
    final existingPlaylistIds =
        ((libraryBox.get('playlists', defaultValue: const []) as List)
                .whereType<Map>()
                .map((m) => (m['id'] ?? '').toString())
                .where((id) => id.isNotEmpty))
            .toSet();
    final existingHistoryIds =
        Hive.box('ListeningHistory').keys.map((k) => k.toString()).toSet();

    final likedList = (decoded['liked'] as List).whereType<Map>().toList();
    final playlistList =
        (decoded['playlists'] as List).whereType<Map>().toList();
    final historyMap = decoded['history'] is Map
        ? (decoded['history'] as Map)
        : const <String, dynamic>{};
    final prefsMap = decoded['prefs'] is Map
        ? (decoded['prefs'] as Map)
        : const <String, dynamic>{};

    final likedToAdd = likedList
        .map((m) => (m['videoId'] ?? '').toString())
        .where((id) => id.isNotEmpty && !existingLikedIds.contains(id))
        .toSet()
        .length;
    final playlistsToAdd = playlistList
        .map((m) => (m['id'] ?? '').toString())
        .where((id) => id.isNotEmpty && !existingPlaylistIds.contains(id))
        .toSet()
        .length;
    final historyToAdd = historyMap.keys
        .map((k) => k.toString())
        .where((id) => id.isNotEmpty && !existingHistoryIds.contains(id))
        .length;
    final allowSet = allowedPrefKeys.toSet();
    final prefCount = prefsMap.keys
        .where((k) => allowSet.contains(k.toString()))
        .length;

    return BackupPreview(
      totalLiked: likedList.length,
      likedToAdd: likedToAdd,
      totalPlaylists: playlistList.length,
      playlistsToAdd: playlistsToAdd,
      totalHistory: historyMap.length,
      historyToAdd: historyToAdd,
      prefCount: prefCount,
      data: decoded,
    );
  }

  /// Validates and merges a backup JSON string into local Hive boxes without
  /// deleting existing data or creating duplicates.
  static Future<BackupImportResult> importFromJson(String rawJson) async {
    final decoded = _validateAndParse(rawJson);

    final libraryBox = Hive.box('LibraryBox');

    // Merge liked songs deduplicated by videoId (existing order preserved).
    final existingLiked =
        (libraryBox.get('liked', defaultValue: const []) as List)
            .whereType<Map>()
            .map((m) => Map<String, dynamic>.from(m))
            .toList();
    final seenLiked = existingLiked
        .map((m) => (m['videoId'] ?? '').toString())
        .where((id) => id.isNotEmpty)
        .toSet();
    var likedAdded = 0;
    for (final raw in (decoded['liked'] as List).whereType<Map>()) {
      final map = Map<String, dynamic>.from(raw);
      final id = (map['videoId'] ?? '').toString();
      if (id.isEmpty || seenLiked.contains(id)) continue;
      seenLiked.add(id);
      existingLiked.add(map);
      likedAdded++;
    }
    await libraryBox.put('liked', existingLiked);

    // Merge playlists deduplicated by id; merge tracks inside matching playlists.
    final existingPlaylists =
        (libraryBox.get('playlists', defaultValue: const []) as List)
            .whereType<Map>()
            .map((m) => Map<String, dynamic>.from(m))
            .toList();
    final plIndexById = <String, int>{
      for (var i = 0; i < existingPlaylists.length; i++)
        if ((existingPlaylists[i]['id'] ?? '').toString().isNotEmpty)
          existingPlaylists[i]['id'].toString(): i,
    };
    var playlistsAdded = 0;
    for (final raw in (decoded['playlists'] as List).whereType<Map>()) {
      final incoming = Map<String, dynamic>.from(raw);
      final id = (incoming['id'] ?? '').toString();
      if (id.isEmpty) continue;
      final existingIdx = plIndexById[id];
      if (existingIdx == null) {
        plIndexById[id] = existingPlaylists.length;
        existingPlaylists.add(incoming);
        playlistsAdded++;
      } else {
        final target = existingPlaylists[existingIdx];
        final targetTracks = (target['tracks'] as List? ?? const [])
            .whereType<Map>()
            .map((m) => Map<String, dynamic>.from(m))
            .toList();
        final seenTracks = targetTracks
            .map((m) => (m['videoId'] ?? '').toString())
            .where((vid) => vid.isNotEmpty)
            .toSet();
        for (final tRaw in (incoming['tracks'] as List? ?? const [])
            .whereType<Map>()) {
          final t = Map<String, dynamic>.from(tRaw);
          final vid = (t['videoId'] ?? '').toString();
          if (vid.isEmpty || seenTracks.contains(vid)) continue;
          seenTracks.add(vid);
          targetTracks.add(t);
        }
        target['tracks'] = targetTracks;
      }
    }
    await libraryBox.put('playlists', existingPlaylists);

    // Merge listening history by videoId (keep higher play count & latest ts).
    var historyAdded = 0;
    final historyRaw = decoded['history'];
    if (historyRaw is Map) {
      final historyBox = Hive.box('ListeningHistory');
      for (final entry in historyRaw.entries) {
        if (entry.value is! Map) continue;
        final id = entry.key.toString();
        final incoming = Map<String, dynamic>.from(entry.value as Map);
        final inCount = _asNonNegInt(incoming['count']);
        final inLast = _asNonNegInt(incoming['lastMs']);
        final inFirst = _asNonNegInt(incoming['firstMs']);
        if (inCount != null) incoming['count'] = inCount;
        if (inLast != null) incoming['lastMs'] = inLast;
        if (inFirst != null) incoming['firstMs'] = inFirst;
        final existing = historyBox.get(id);
        if (existing is! Map) {
          await historyBox.put(id, incoming);
          historyAdded++;
        } else {
          final exCount = _asNonNegInt(existing['count']) ?? 0;
          final exLast = _asNonNegInt(existing['lastMs']) ?? 0;
          final safeInCount = inCount ?? 0;
          final safeInLast = inLast ?? 0;
          if (safeInCount > exCount || safeInLast > exLast) {
            await historyBox.put(id, {
              ...Map<String, dynamic>.from(existing),
              'count': safeInCount > exCount ? safeInCount : exCount,
              'lastMs': safeInLast > exLast ? safeInLast : exLast,
            });
          }
        }
      }
    }

    var prefCount = 0;
    final prefsRaw = decoded['prefs'];
    if (prefsRaw is Map) {
      final prefsBox = Hive.box('AppPrefs');
      final allowSet = allowedPrefKeys.toSet();
      for (final entry in prefsRaw.entries) {
        final key = entry.key.toString();
        if (!allowSet.contains(key)) continue;
        if (!_isValidPrefValue(key, entry.value)) continue;
        await prefsBox.put(key, entry.value);
        prefCount++;
      }
    }

    return BackupImportResult(
      likedAdded: likedAdded,
      playlistsAdded: playlistsAdded,
      historyAdded: historyAdded,
      prefCount: prefCount,
    );
  }

  static Map<String, dynamic> _validateAndParse(String rawJson) {
    if (utf8.encode(rawJson).length > maxBackupBytes) {
      throw const BackupFormatException(
        'Backup file is too large (maximum 10 MiB).',
      );
    }
    final trimmed = rawJson.trim();
    if (trimmed.isEmpty) {
      throw const BackupFormatException('The backup file is empty.');
    }

    final dynamic decoded;
    try {
      decoded = jsonDecode(trimmed);
    } on FormatException {
      throw const BackupFormatException(
        'That file is not valid JSON. Pick an Ember backup file.',
      );
    }

    if (decoded is! Map) {
      throw const BackupFormatException(
        'Invalid backup format: expected a JSON object.',
      );
    }

    final app = decoded['app'];
    if (app is! String || !acceptedAppIds.contains(app)) {
      throw const BackupFormatException(
        'This does not look like an Ember backup file.',
      );
    }

    final version = decoded['schemaVersion'];
    if (version is! int) {
      throw const BackupFormatException(
        'Backup is missing a valid schemaVersion.',
      );
    }
    if (version != currentSchemaVersion) {
      throw BackupFormatException(
        'Unsupported backup version ($version). This app supports version $currentSchemaVersion.',
      );
    }

    if (decoded['liked'] is! List || decoded['playlists'] is! List) {
      throw const BackupFormatException(
        'Backup is corrupted: liked songs or playlists are missing.',
      );
    }

    return Map<String, dynamic>.from(decoded);
  }

  static int? _asNonNegInt(dynamic v) {
    if (v is int && v >= 0) return v;
    if (v is num && v.isFinite && v >= 0) return v.toInt();
    return null;
  }

  static bool _isValidPrefValue(String key, dynamic value) {
    switch (key) {
      case 'loopMode':
      case 'shuffleMode':
      case 'dataSaver':
      case 'eqEnabled':
      case 'loudnessNormalization':
        return value is bool;
      case 'qualityPref':
      case 'bufferSize':
        return value is String || value is int;
      case 'eqBands':
        return value is List && value.every((e) => e is num && e.isFinite);
      case 'searchHistory':
        return value is List && value.every((e) => e is Map || e is String);
      default:
        return false;
    }
  }

  static Map<String, dynamic> _normalizeMap(Map raw) {
    final out = <String, dynamic>{};
    raw.forEach((k, v) {
      out[k.toString()] = _normalizeJsonValue(v);
    });
    return out;
  }

  static dynamic _normalizeJsonValue(dynamic v) {
    if (v is DateTime) return v.toIso8601String();
    if (v is Map) return _normalizeMap(v);
    if (v is List) return v.map(_normalizeJsonValue).toList(growable: false);
    return v;
  }
}
