// services/home_feed_cache.dart
//
// Caches the last loaded YouTube Music home feed in Hive CacheBox, scoped to
// the active account fingerprint so sign-out or account switches never leak
// another account's feed.

import 'package:hive_flutter/hive_flutter.dart';

import 'yt_music_service.dart';

class HomeFeedCache {
  HomeFeedCache._();

  static const _boxName = 'CacheBox';
  static const _cacheKey = 'yt_home_feed_v1';

  static YtHomeFeedResult? load(String expectedAccount) {
    if (!Hive.isBoxOpen(_boxName)) return null;
    try {
      final raw = Hive.box(_boxName).get(_cacheKey);
      if (raw is! Map) return null;
      final account = raw['account'] as String?;
      if (account != expectedAccount) return null;

      final shelvesRaw = raw['shelves'];
      if (shelvesRaw is! List) return null;

      final shelves = shelvesRaw
          .whereType<Map>()
          .map((m) => YtHomeShelf.fromJson(Map<String, dynamic>.from(m)))
          .where((s) => s.title.isNotEmpty && !s.isEmpty)
          .toList();
      if (shelves.isEmpty) return null;

      final continuation = raw['continuation'] as String?;
      return YtHomeFeedResult(
        shelves: shelves,
        continuation:
            continuation != null && continuation.isNotEmpty ? continuation : null,
      );
    } catch (_) {
      return null;
    }
  }

  static Future<void> save(String account, YtHomeFeedResult result) async {
    if (!Hive.isBoxOpen(_boxName)) return;
    if (result.shelves.isEmpty) return;
    try {
      await Hive.box(_boxName).put(_cacheKey, {
        'account': account,
        'shelves': result.shelves.map((s) => s.toJson()).toList(),
        'continuation': result.continuation,
      });
    } catch (_) {}
  }

  static Future<void> clear() async {
    if (!Hive.isBoxOpen(_boxName)) return;
    try {
      await Hive.box(_boxName).delete(_cacheKey);
    } catch (_) {}
  }
}
