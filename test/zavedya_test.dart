import 'package:flutter_test/flutter_test.dart';
import 'package:zavedown/services/providers/provider.dart';
import 'package:zavedown/services/providers/zavedya.dart';

/// The API is the app's primary resolver — its JSON must map cleanly onto the
/// app's MediaResult with no network in the loop.
void main() {
  test('maps downloads[], watermark flag and stats', () {
    final r = ZavedyaApiProvider.parse({
      'status': 'success',
      'platform': 'tiktok',
      'kind': 'video',
      'title': 'how many frogs',
      'duration': 24,
      'thumbnail': 'https://cdn/thumb.jpg',
      'uploader': {'username': 'tiktok', 'fullName': 'TikTok', 'url': 'https://tiktok/@tiktok'},
      'stats': {'views': 598700, 'likes': 98900, 'comments': 1290, 'reposts': 362},
      'downloads': [
        {'label': 'HD · no watermark', 'quality': 'hd', 'watermark': false, 'format': 'MP4', 'size': null, 'url': 'https://api.zavedya.id/api/dl?d=aaa'},
        {'label': 'HD · with watermark', 'quality': 'hd_wm', 'watermark': true, 'format': 'MP4', 'size': 1000, 'url': 'https://api.zavedya.id/api/dl?d=bbb'},
        {'label': 'Audio · MP3', 'quality': 'mp3', 'watermark': false, 'format': 'MP3', 'url': 'https://api.zavedya.id/api/dl?d=ccc'},
      ],
    }, 'https://www.tiktok.com/@tiktok/video/1');

    expect(r.platform, 'tiktok');
    expect(r.provider, 'zavedya');
    expect(r.duration, 24);
    expect(r.durationLabel, '0:24');
    expect(r.author, 'TikTok');
    expect(r.authorHandle, '@tiktok');
    expect(r.downloads, hasLength(3));
    expect(r.downloads[0].isVideo, isTrue);
    expect(r.downloads[0].watermark, isFalse);
    expect(r.downloads[1].watermark, isTrue);
    expect(r.downloads[2].isAudio, isTrue);
    expect(r.downloads[2].ext, 'mp3');
    expect(r.stats?.views, 598700);
    expect(r.stats?.shares, 362);
    expect(r.previewVideo, isNotNull);
  });

  test('a lone downloadUrl maps to a single option (audio)', () {
    final r = ZavedyaApiProvider.parse({
      'status': 'success',
      'platform': 'youtube',
      'kind': 'audio',
      'title': 'Rick Astley',
      'type': 'mp3',
      'quality': '128k',
      'downloadUrl': 'https://api.zavedya.id/api/dl?d=zzz',
    }, 'https://youtu.be/dQw4w9WgXcQ');

    expect(r.downloads, hasLength(1));
    expect(r.downloads.first.isAudio, isTrue);
    expect(r.downloads.first.label, 'Audio');
    expect(r.slides, isEmpty);
  });

  test('image downloads become the slideshow slides', () {
    final r = ZavedyaApiProvider.parse({
      'status': 'success',
      'platform': 'instagram',
      'kind': 'image',
      'title': 'photo post',
      'downloads': [
        {'label': 'Photo 1', 'quality': 'image', 'format': 'JPG', 'url': 'https://api.zavedya.id/api/dl?d=p1'},
        {'label': 'Photo 2', 'quality': 'image', 'format': 'JPG', 'url': 'https://api.zavedya.id/api/dl?d=p2'},
      ],
    }, 'https://www.instagram.com/p/x/');

    expect(r.slides, hasLength(2));
    expect(r.isSlideshow, isTrue);
  });

  test('a body with no media throws ResolveError', () {
    expect(
      () => ZavedyaApiProvider.parse(
        {'status': 'success', 'platform': 'tiktok', 'title': 'no media'},
        'https://www.tiktok.com/@a/video/1',
      ),
      throwsA(isA<ResolveError>()),
    );
  });
}
