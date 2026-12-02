// Probes the on-device search sources against the real APIs.
//   dart run tool/probe_search.dart [query]
import 'package:zavedown/models/search.dart';
import 'package:zavedown/services/search.dart';

Future<void> main(List<String> args) async {
  final q = args.isEmpty ? 'kucing' : args.first;
  const search = MediaSearch();

  for (final kind in SearchKind.values) {
    final sw = Stopwatch()..start();
    try {
      final hits = await search.search(q, kind);
      final byPlatform = <String, int>{};
      for (final h in hits) {
        byPlatform[h.platform] = (byPlatform[h.platform] ?? 0) + 1;
      }
      print('OK   [${kind.name}] "$q" -> ${hits.length} hasil '
          '${sw.elapsedMilliseconds}ms  $byPlatform');
      for (final h in hits.take(3)) {
        print('       ${h.platform.padRight(10)} ${h.title} '
            '${h.durationLabel.isEmpty ? '' : '(${h.durationLabel})'}');
      }
    } catch (e) {
      print('FAIL [${kind.name}] $e');
    }
  }
}
