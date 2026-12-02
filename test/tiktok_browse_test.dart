import 'package:flutter_test/flutter_test.dart';
import 'package:zavedown/screens/tiktok_browse_screen.dart';

void main() {
  test('search page keeps the keyword intact', () {
    final uri = TikTokBrowseScreen.searchUri('kucing lucu & viral');
    expect(uri.host, 'www.tiktok.com');
    expect(uri.path, '/search');
    expect(uri.queryParameters['q'], 'kucing lucu & viral');
  });

  test('post links count as a pick', () {
    expect(
      TikTokBrowseScreen.isVideoUrl(
          'https://www.tiktok.com/@kucing.lucu/video/7301234567890123456'),
      isTrue,
    );
    expect(
      TikTokBrowseScreen.isVideoUrl(
          'https://www.tiktok.com/@kucing.lucu/photo/7301234567890123456'),
      isTrue,
    );
    // Search engine results sometimes drop the @user segment.
    expect(
      TikTokBrowseScreen.isVideoUrl(
          'https://www.tiktok.com/video/7301234567890123456'),
      isTrue,
    );
    // Share links are short; the engine resolves the redirect.
    expect(TikTokBrowseScreen.isVideoUrl('https://vm.tiktok.com/ZMabc123/'),
        isTrue);
    expect(TikTokBrowseScreen.isVideoUrl('https://vt.tiktok.com/ZSabc123/'),
        isTrue);
  });

  test('everything else keeps browsing', () {
    expect(
      TikTokBrowseScreen.isVideoUrl('https://www.tiktok.com/search?q=kucing'),
      isFalse,
    );
    expect(
      TikTokBrowseScreen.isVideoUrl('https://www.tiktok.com/@kucing.lucu'),
      isFalse,
    );
    expect(TikTokBrowseScreen.isVideoUrl('https://www.tiktok.com/foryou'),
        isFalse);
    // A video id must be a real id, not a word.
    expect(TikTokBrowseScreen.isVideoUrl('https://www.tiktok.com/@a/video/12'),
        isFalse);
  });
}
