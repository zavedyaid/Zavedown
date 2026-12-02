import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zavedown/models/media.dart';
import 'package:zavedown/services/slideshow.dart';

/// The slide -> ZIP path, verified for real: the produced bytes are unzipped
/// again and every slide plus caption.txt must be inside.
void main() {
  test('buildZip bundles every slide and a caption', () async {
    final tmp = await Directory.systemTemp.createTemp('zavedown-zip-test');
    addTearDown(() => tmp.delete(recursive: true));

    final first = File('${tmp.path}/one.jpg')..writeAsBytesSync([1, 2, 3]);
    final second = File('${tmp.path}/two.png')..writeAsBytesSync([4, 5]);

    final result = MediaResult(
      platform: 'tiktok',
      title: 'Liburan di Bali 2026',
      author: 'Zave',
      authorHandle: '@zave',
      sourceUrl: 'https://tiktok.com/@zave/video/1',
      slides: const ['https://x/1.jpg', 'https://x/2.png'],
      downloads: const [],
    );

    final bytes = await SlideBundle.buildZip(result, [first, second]);
    final zip = ZipDecoder().decodeBytes(bytes);
    final names = zip.files.map((f) => f.name).toList();

    expect(names, contains('Liburan di Bali 2026-01.jpg'));
    expect(names, contains('Liburan di Bali 2026-02.png'));
    expect(names, contains('caption.txt'));

    final caption =
        String.fromCharCodes(zip.files.firstWhere((f) => f.name == 'caption.txt').content);
    expect(caption, contains('Liburan di Bali 2026'));
    expect(caption, contains('Sumber'));
  });
}
