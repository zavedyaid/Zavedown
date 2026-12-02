// Live probe of the resolver chain — run with:
//   dart run tool/probe_api.dart
// Every link is resolved on-device against the scraped upstreams (siputzx for
// TikTok/IG/X/Facebook, the Invidious instance for YouTube); prints the mapped
// MediaResult. Nothing here talks to api.zavedya.id.
import 'package:zavedown/services/engine.dart';

const cases = <(String, String)>[
  ('tiktok', 'https://www.tiktok.com/@scout2015/video/6718335390845095173'),
  ('youtube', 'https://www.youtube.com/watch?v=dQw4w9WgXcQ'),
  ('youtu.be', 'https://youtu.be/dQw4w9WgXcQ'),
  ('twitter', 'https://x.com/NASA/status/2125641758432284978'),
  ('facebook', 'https://www.facebook.com/watch/?v=1677986407403540'),
  ('instagram', 'https://www.instagram.com/reel/DfpowZdlfMz/'),
  ('pinterest', 'https://www.pinterest.com/pin/664281013778109217/'),
];

Future<void> main() async {
  final engine = DownloadEngine();
  for (final (label, url) in cases) {
    final sw = Stopwatch()..start();
    try {
      final r = await engine.resolve(url);
      print('OK   [$label] ${sw.elapsedMilliseconds}ms  via=${r.provider} '
          'platform=${r.platform} title="${_t(r.title)}" ${r.authorHandle ?? r.author ?? ''}');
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
