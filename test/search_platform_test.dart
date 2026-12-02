import 'package:flutter_test/flutter_test.dart';
import 'package:zavedown/models/search.dart';
import 'package:zavedown/services/search.dart';

void main() {
  test('video search offers TikTok, YouTube and Pinterest', () {
    final chips = SearchPlatform.forKind(SearchKind.video);
    expect(chips, contains(SearchPlatform.tiktok));
    expect(chips, contains(SearchPlatform.youtube));
    expect(chips, contains(SearchPlatform.pinterest));
  });

  test('Pinterest answers video and photo queries, not audio', () {
    expect(SearchPlatform.pinterest.allows('pinterest'), isTrue);
    expect(SearchPlatform.audio.allows('pinterest'), isFalse);
  });

  test('TikTok results are pulled out of a search engine redirect', () {
    // DuckDuckGo wraps the target in ?uddg=; matching the raw href finds
    // nothing even when the page is full of videos.
    const html = '''
<a href="//duckduckgo.com/l/?uddg=https%3A%2F%2Fwww.tiktok.com%2F%40kucing.lucu%2Fvideo%2F7301234567890123456">Kucing lucu banget</a>
<a href="//duckduckgo.com/l/?uddg=https%3A%2F%2Fwww.tiktok.com%2F%40lain%2Fvideo%2F7301234567890123457">Video lain</a>
''';
    final hits = MediaSearch.tiktokLinks(html);
    expect(hits.length, 2);
    expect(hits.first.url, contains('/@kucing.lucu/video/'));
    expect(hits.first.title, 'Kucing lucu banget');
  });

  test('bare TikTok links in RSS are found too', () {
    const html =
        '<link>https://www.tiktok.com/@a/video/7301234567890123458</link>';
    final hits = MediaSearch.tiktokLinks(html);
    expect(hits, hasLength(1));
    expect(hits.first.url, contains('7301234567890123458'));
  });
}
