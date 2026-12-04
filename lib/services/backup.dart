import 'dart:convert';

import 'config.dart';
import 'history_store.dart';

/// Backup ringan: setelan + favorit + daftar riwayat, ditukar lewat clipboard
/// (JSON). File media sendiri tidak ikut — ini untuk pindah HP tanpa harus
/// menyusun ulang preferensi dan bintang favorit.
class AppBackup {
  static const _version = 1;

  static String export(AppConfig config, HistoryStore history) {
    final favorites = history.records
        .where((r) => r.favorite)
        .map((r) => r.path)
        .toList();
    final items = history.records
        .map((r) => {
              'title': r.title,
              'path': r.path,
              'platform': r.platform,
              if (r.sourceUrl != null) 'sourceUrl': r.sourceUrl,
              'favorite': r.favorite,
            })
        .toList();
    return const JsonEncoder.withIndent('  ').convert({
      'app': 'zavedown',
      'version': _version,
      'exportedAt': DateTime.now().toIso8601String(),
      'settings': {
        'themeMode': config.themeMode,
        'defaultQuality': config.defaultQuality,
        'maxParallel': config.maxParallel,
        'autoClipboard': config.autoClipboard,
        'slideSeconds': config.slideSeconds,
      },
      'searches': config.recentSearches,
      'favorites': favorites,
      'history': items,
    });
  }

  /// Returns how many favorites/settings were applied.
  static Future<(int, int)> restore(
    String text,
    AppConfig config,
    HistoryStore history,
  ) async {
    final raw = jsonDecode(text);
    if (raw is! Map) throw Exception('Backup bukan JSON objek');
    if (raw['app'] != 'zavedown') throw Exception('Bukan backup ZaveDown');

    var settings = 0;
    final s = raw['settings'];
    if (s is Map) {
      final theme = s['themeMode']?.toString();
      if (const ['system', 'light', 'dark'].contains(theme)) {
        config.themeMode = theme!;
        settings++;
      }
      final quality = s['defaultQuality']?.toString();
      if (quality != null && quality.isNotEmpty) {
        await config.setDefaultQuality(quality);
        settings++;
      }
      final parallel = (s['maxParallel'] as num?)?.toInt();
      if (parallel != null) {
        await config.setMaxParallel(parallel);
        settings++;
      }
      final autoClip = s['autoClipboard'];
      if (autoClip is bool) {
        await config.setAutoClipboard(autoClip);
        settings++;
      }
      final seconds = (s['slideSeconds'] as num?)?.toInt();
      if (seconds != null) {
        await config.setSlideSeconds(seconds);
        settings++;
      }
    }

    var favorites = 0;
    final favList = raw['favorites'];
    if (favList is List) {
      final paths = favList.map((e) => e.toString()).toSet();
      for (final r in history.records) {
        final want = paths.contains(r.path);
        if (r.favorite == want) continue;
        await history.setFavorite(r.path, want);
        favorites++;
      }
    }

    final searches = raw['searches'];
    if (searches is List) {
      for (final q in searches.map((e) => e.toString())) {
        await config.addSearch(q);
      }
    }

    return (favorites, settings);
  }
}
