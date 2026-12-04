// Resolve satu link lewat DownloadEngine yang sama dengan app (pure Dart):
//   dart run tool/probe_ig.dart "https://www.instagram.com/reel/<code>/"
// Jalur yang diuji: mirror /ig/resolve -> crawler Googlebot -> embed.
import 'package:zavedown/services/engine.dart';
import 'package:zavedown/services/providers/provider.dart';

Future<void> main(List<String> args) async {
  final url = args.isEmpty ? '' : args.first.trim();
  if (url.isEmpty) {
    print('pakai: dart run tool/probe_ig.dart "<link instagram>"');
    return;
  }
  final watch = Stopwatch()..start();
  try {
    final result = await DownloadEngine().resolve(url);
    watch.stop();
    print('OK  ${watch.elapsedMilliseconds} ms · ${result.platform} · ${result.title}');
    print('    author : ${result.author ?? '-'}');
    print('    thumb  : ${result.thumbnail ?? '-'}');
    print('    stats  : likes=${result.stats?.likes} comments=${result.stats?.comments}');
    for (final d in result.downloads) {
      print('    - ${d.label} [${d.ext}] ${d.url}');
    }
  } on ResolveError catch (e) {
    watch.stop();
    print('FAIL ${watch.elapsedMilliseconds} ms\n${e.message}');
  } catch (e) {
    print('FAIL ${watch.elapsedMilliseconds} ms\n$e');
  }
}
