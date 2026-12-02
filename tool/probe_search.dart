// Probes the on-device search sources against the real APIs.
//   dart run tool/probe_search.dart [query]
import 'package:zavedown/models/search.dart';
import 'package:zavedown/services/search.dart';

Future<void> main(List<String> args) async {
  final q = args.isEmpty ? 'kucing' : args.first;
  const search = MediaSearch();

  for (final kind in SearchKind.values) {
    for (final platform in SearchPlatform.values) {
      if (!_applies(kind, platform)) continue;
      final sw = Stopwatch()..start();
      try {
        final hits = await search.search(q, kind, platform: platform);
        final byPlatform = <String, int>{};
        for (final h in hits) {
          byPlatform[h.platform] = (byPlatform[h.platform] ?? 0) + 1;
        }
        print('OK   [${kind.name}/${platform.name}] ${hits.length} hasil '
            '${sw.elapsedMilliseconds}ms  $byPlatform');
        for (final h in hits.take(2)) {
          final link = h.directUrl ?? h.url;
          print('       ${h.platform.padRight(10)} ${h.title} -> '
              '${link.length > 70 ? link.substring(0, 70) : link}');
        }
      } catch (e) {
        print('FAIL [${kind.name}/${platform.name}] $e');
      }
    }
  }
}

/// Only the combinations the UI can actually offer.
bool _applies(SearchKind kind, SearchPlatform platform) {
  switch (platform) {
    case SearchPlatform.all:
      return false;
    case SearchPlatform.tiktok:
    case SearchPlatform.youtube:
    case SearchPlatform.pinterest:
      return true;
    case SearchPlatform.photo:
      return kind == SearchKind.photo;
    case SearchPlatform.audio:
      return kind == SearchKind.audio;
  }
}
