import 'package:flutter_test/flutter_test.dart';

import 'package:zavedown/services/platform.dart';

void main() {
  test('detects platform from host', () {
    expect(detectPlatform('https://www.tiktok.com/@x/video/1'), PlatformKind.tiktok);
    expect(detectPlatform('https://vm.tiktok.com/abc'), PlatformKind.tiktok);
    expect(detectPlatform('https://x.com/u/status/1'), PlatformKind.twitter);
    expect(detectPlatform('https://youtu.be/abc'), PlatformKind.youtube);
    expect(detectPlatform('https://www.instagram.com/reel/x/'), PlatformKind.instagram);
    expect(detectPlatform('https://example.com/x'), PlatformKind.generic);
  });

  test('looksLikeUrl', () {
    expect(looksLikeUrl('https://a.com/b'), isTrue);
    expect(looksLikeUrl('not a url'), isFalse);
    expect(looksLikeUrl(''), isFalse);
  });
}
