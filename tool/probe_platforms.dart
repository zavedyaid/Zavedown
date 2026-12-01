// Probes the on-device providers against real URLs. Pure Dart, no Flutter.
//   dart run tool/probe_platforms.dart
import 'package:zavedown/services/providers/facebook.dart';
import 'package:zavedown/services/providers/instagram.dart';
import 'package:zavedown/services/providers/pinterest.dart';
import 'package:zavedown/services/providers/youtube.dart';

const cases = <(String, String)>[
  ('youtube', 'https://www.youtube.com/watch?v=dQw4w9WgXcQ'),
  ('youtube', 'https://youtu.be/dQw4w9WgXcQ'),
  ('facebook', 'https://www.facebook.com/watch/?v=10153231379946729'),
  ('pinterest', 'https://www.pinterest.com/pin/664281013778109217/'),
  ('instagram', 'https://www.instagram.com/reel/Df9dp3KhjDj/'),
];

Future<void> main() async {
  var pass = 0;
  for (final (kind, url) in cases) {
    final provider = switch (kind) {
      'youtube' => YoutubeProvider(),
      'facebook' => FacebookProvider(),
      'pinterest' => PinterestProvider(),
      _ => InstagramProvider(),
    };
    try {
      final r = await provider.resolve(url);
      print('OK   [$kind] ${r.title}');
      if (r.author != null) print('       author: ${r.author}');
      print('       thumb: ${r.thumbnail?.substring(0, r.thumbnail!.length.clamp(0, 70))}');
      for (final d in r.downloads) {
        print('       - ${d.label}  [${d.ext}]  ${d.url.substring(0, d.url.length.clamp(0, 70))}');
      }
      pass++;
    } catch (e) {
      print('FAIL [$kind] $url\n       $e');
    }
  }
  print('\n$pass/${cases.length} resolved');
}
