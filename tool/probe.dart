// Live probe of the on-device scrapers — run with: dart run tool/probe.dart
// Verifies each provider against the real site right now.
import 'package:zavedown/services/providers/ssstik.dart';
import 'package:zavedown/services/providers/tikwm.dart';
import 'package:zavedown/services/providers/snaptik.dart';
import 'package:zavedown/services/providers/fxtwitter.dart';
import 'package:zavedown/services/providers/provider.dart';

Future<void> check(String name, DownloadProvider p, String url) async {
  final sw = Stopwatch()..start();
  try {
    final r = await p.resolve(url);
    print('OK   $name  (${sw.elapsedMilliseconds}ms)  provider=${r.provider}  '
        'title="${r.title}"  author=${r.author} ${r.authorHandle}');
    print('       stats v=${r.stats?.views} l=${r.stats?.likes} '
        'c=${r.stats?.comments} s=${r.stats?.shares}  slides=${r.slides.length} '
        'comments=${r.comments.length}  music="${r.musicTitle}"');
    for (final c in r.comments.take(3)) {
      print('       # ${c.likes}♥ ${c.author} ${c.handle}: ${c.text}');
    }
    for (final d in r.downloads.take(6)) {
      print('       - ${d.label} [${d.quality}/${d.ext}] ${d.url.substring(0, d.url.length.clamp(0, 90))}');
    }
  } catch (e) {
    print('FAIL $name  (${sw.elapsedMilliseconds}ms)  $e');
  }
}

Future<void> main() async {
  const tiktok = 'https://www.tiktok.com/@tiktok/video/7106594312292453675';
  const tweet = 'https://x.com/jack/status/20';
  const tweetMedia = 'https://twitter.com/NASA/status/1737811190227685856';

  await check('tikwm    ', TikwmProvider(), tiktok);
  await check('snaptik  ', SnaptikProvider(), tiktok);
  await check('ssstik   ', SsstikProvider(), tiktok);
  await check('fxtwitter', FxTwitterProvider(), tweet);
  await check('fxtwitter', FxTwitterProvider(), tweetMedia);
}
