import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:zavedown/services/search.dart';

/// Search engines never put a TikTok link in the anchor href: each one wraps
/// it (DDG `uddg=`, Bing `u=a1<base64>`, Yahoo `/RU=`). The app used to match
/// the raw href, so a page full of results still produced zero TikTok hits.
void main() {
  String bing(String target) =>
      'https://www.bing.com/ck/a?!&&p=abc&u=a1${base64Url.encode(utf8.encode(target))}&ntb=1';

  test('DuckDuckGo redirect is decoded', () {
    final html = '<a class="result__a" '
        'href="//duckduckgo.com/l/?uddg=https%3A%2F%2Fwww.tiktok.com%2F%40kucing.lucu'
        '%2Fvideo%2F7301234567890123456&amp;rut=zz">Kucing lucu banget #kucing</a>';

    final hits = MediaSearch.tiktokLinks(html);
    expect(hits, hasLength(1));
    expect(hits.single.url, 'https://www.tiktok.com/@kucing.lucu/video/7301234567890123456');
    expect(hits.single.author, 'kucing.lucu');
    expect(hits.single.title, 'Kucing lucu banget #kucing');
  });

  test('Bing base64 wrapper is decoded', () {
    final target = 'https://www.tiktok.com/@kucing.jangan/video/7401112223334445555';
    final html = '<li class="b_algo"><h2><a href="${bing(target)}">'
        'Kucing jangan di-<b>ganggu</b></a></h2></li>';

    final hits = MediaSearch.tiktokLinks(html);
    expect(hits, hasLength(1));
    expect(hits.single.url, target);
    // Markup inside the anchor text is stripped, not shown to the user.
    expect(hits.single.title, 'Kucing jangan di- ganggu');
  });

  test('Yahoo RU wrapper is decoded', () {
    final html = '<a href="https://r.search.yahoo.com/_ylt=AwrE/'
        'RU=https%3a%2f%2fwww.tiktok.com%2f%40kucing%2fvideo%2f9123456789012345678'
        '/RK=2/RS=abc">Video kucing</a>';

    final hits = MediaSearch.tiktokLinks(html);
    expect(hits, hasLength(1));
    expect(hits.single.url, 'https://www.tiktok.com/@kucing/video/9123456789012345678');
  });

  test('direct links and RSS items work, duplicates collapse', () {
    const html = '<a href="https://www.tiktok.com/@a/video/1">Satu</a>'
        '<item><title>Dua</title>'
        '<link>https://www.tiktok.com/@b/video/2</link></item>'
        '<a href="https://www.tiktok.com/@a/video/1">Satu lagi</a>';

    final hits = MediaSearch.tiktokLinks(html);
    expect(hits.map((h) => h.url).toList(), [
      'https://www.tiktok.com/@a/video/1',
      'https://www.tiktok.com/@b/video/2',
    ]);
    expect(hits.first.title, 'Satu');
  });

  test('a page with no TikTok links yields nothing', () {
    expect(MediaSearch.tiktokLinks('<p>tidak ada hasil</p>'), isEmpty);
    expect(MediaSearch.resolveResultUrl('https://example.test/x'),
        'https://example.test/x');
  });
}
