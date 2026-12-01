// Live probe of the Zavedya API provider — run with:
//   dart run tool/probe_api.dart
// Every link goes through api.zavedya.id; prints the mapped MediaResult.
import 'package:zavedown/services/providers/zavedya.dart';

const cases = <(String, String)>[
  ('tiktok', 'https://www.tiktok.com/@tiktok/video/7106594312292453675'),
  ('youtube', 'https://www.youtube.com/watch?v=dQw4w9WgXcQ'),
  ('youtu.be', 'https://youtu.be/dQw4w9WgXcQ'),
  ('twitter', 'https://x.com/NASA/status/2125641758432284978'),
  ('facebook', 'https://www.facebook.com/watch/?v=1677986407403540'),
  ('instagram', 'https://www.instagram.com/reel/DfpowZdlfMz/'),
  ('pinterest', 'https://www.pinterest.com/pin/664281013778109217/'),
  ('dailymotion', 'https://www.dailymotion.com/video/x8jtdgv'),
];

Future<void> main() async {
  final provider = ZavedyaApiProvider();
  for (final (label, url) in cases) {
    final sw = Stopwatch()..start();
    try {
      final r = await provider.resolve(url);
      print('OK   [$label] ${sw.elapsedMilliseconds}ms  platform=${r.platform} '
          'title="${_t(r.title)}" author=${r.author}${r.authorHandle ?? ''}');
      print('       dur=${r.durationLabel} slides=${r.slides.length} '
          'comments=${r.comments.length} stats v=${r.stats?.views} l=${r.stats?.likes}');
      for (final d in r.downloads.take(6)) {
        print('       - ${d.label} [${d.quality}/${d.ext}] wm=${d.watermark} '
            '${d.url.substring(0, d.url.length.clamp(0, 70))}');
      }
    } catch (e) {
      print('FAIL [$label] ${sw.elapsedMilliseconds}ms  $e');
    }
  }
}

String _t(String s) => s.length > 48 ? '${s.substring(0, 48)}…' : s;
