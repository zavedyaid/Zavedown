import 'package:flutter_test/flutter_test.dart';
import 'package:zavedown/services/platform.dart';
import 'package:zavedown/services/providers/provider.dart';
import 'package:zavedown/services/providers/scrape.dart';

/// The scraped upstream API (siputzx) is the app's resolver for TikTok,
/// Instagram, X and Facebook — its JSON must map cleanly onto MediaResult with
/// no network in the loop.
void main() {
  test('tiktok: hd/sd/watermark streams + music', () {
    final r = ScrapeApiProvider.parse(
      PlatformKind.tiktok,
      {
        'id': '6718335390845095173',
        'username': 'scout2015',
        'description': 'Scramble up ur name',
        'cover': 'https://cdn/cover.jpg',
        'duration': 15,
        'play_count': 598700,
        'digg_count': 98900,
        'comment_count': 1290,
        'video': {
          'hd': {'url': 'https://fastdl/v3?hd', 'source': 'https://tokcdn/1.mp4'},
          'sd': {'url': 'https://fastdl/v3?sd', 'source': 'https://tokcdn/2.mp4'},
          'watermark': {'url': 'https://fastdl/v3?wm'},
        },
        'music': {'title': 'original sound', 'url': 'https://fastdl/v3?mp3'},
      },
      'https://www.tiktok.com/@scout2015/video/6718335390845095173',
    );

    expect(r.platform, 'tiktok');
    expect(r.provider, 'scrape');
    expect(r.title, 'Scramble up ur name');
    expect(r.author, 'scout2015');
    expect(r.authorHandle, '@scout2015');
    expect(r.thumbnail, 'https://cdn/cover.jpg');
    expect(r.duration, 15);
    expect(r.stats?.views, 598700);
    expect(r.stats?.likes, 98900);
    expect(r.musicTitle, 'original sound');

    expect(r.downloads, hasLength(4));
    expect(r.downloads[0].quality, 'hd');
    expect(r.downloads[0].watermark, isFalse);
    expect(r.downloads[1].quality, 'hd_wm');
    expect(r.downloads[1].watermark, isTrue);
    expect(r.downloads[2].quality, 'sd');
    expect(r.downloads[3].isAudio, isTrue);
    expect(r.downloads[3].ext, 'mp3');
    expect(r.previewVideo?.url, 'https://fastdl/v3?hd');
  });

  test('tiktok: photo post becomes a slideshow', () {
    final r = ScrapeApiProvider.parse(
      PlatformKind.tiktok,
      {
        'id': '1',
        'description': 'photos',
        'images': ['https://cdn/p1.jpg', 'https://cdn/p2.png'],
      },
      'https://www.tiktok.com/@a/photo/1',
    );

    expect(r.slides, hasLength(2));
    expect(r.isSlideshow, isTrue);
    expect(r.downloads, hasLength(2));
    expect(r.downloads[1].ext, 'png');
  });

  test('instagram: best video first, audio kept as an extra option', () {
    final r = ScrapeApiProvider.parse(
      PlatformKind.instagram,
      {
        'title': 'Spacewalk or moonwalk?',
        'username': 'nasa',
        'likes': 133186,
        'comments': 1821,
        'media': [
          {'type': 'mp4', 'quality': 540, 'label': '540p', 'url': 'https://sss/540.mp4'},
          {'type': 'mp4', 'quality': 720, 'label': '720p', 'url': 'https://sss/720.mp4'},
          {'type': 'm4a', 'url': 'https://sss/audio.m4a'},
        ],
      },
      'https://www.instagram.com/reel/DfpowZdlfMz/',
    );

    expect(r.platform, 'instagram');
    expect(r.authorHandle, '@nasa');
    expect(r.stats?.likes, 133186);
    expect(r.downloads, hasLength(3));
    expect(r.downloads.first.url, 'https://sss/720.mp4');
    expect(r.downloads.first.quality, 'hd');
    expect(r.downloads[1].quality, 'sd');
    expect(r.downloads[2].isAudio, isTrue);
  });

  test('instagram: photo carousel becomes the slideshow', () {
    final r = ScrapeApiProvider.parse(
      PlatformKind.instagram,
      {
        'username': 'nasa',
        'media': [
          {'type': 'jpg', 'url': 'https://sss/p1.jpg'},
          {'type': 'jpg', 'url': 'https://sss/p2.jpg'},
        ],
      },
      'https://www.instagram.com/p/abc/',
    );

    expect(r.slides, hasLength(2));
    expect(r.isSlideshow, isTrue);
  });

  test('facebook: quality rows and a "2:04" duration', () {
    final r = ScrapeApiProvider.parse(
      PlatformKind.facebook,
      {
        'title': 'Facebook Video',
        'duration': '2:04',
        'thumbnail': 'https://fbcdn/thumb.jpg',
        'downloads': [
          {'quality': '720p (HD)', 'type': 'video', 'url': 'https://snapcdn/720'},
          {'quality': '360p (SD)', 'type': 'video', 'url': 'https://snapcdn/360'},
        ],
      },
      'https://www.facebook.com/watch/?v=1677986407403540',
    );

    expect(r.platform, 'facebook');
    expect(r.duration, 124);
    expect(r.durationLabel, '2:04');
    expect(r.thumbnail, 'https://fbcdn/thumb.jpg');
    expect(r.downloads, hasLength(2));
    expect(r.downloads.first.quality, 'hd');
    expect(r.downloads.first.label, 'Video 720p (HD) · MP4');
    expect(r.downloads[1].quality, 'sd');
  });

  test('twitter: video link + poster as thumbnail', () {
    final r = ScrapeApiProvider.parse(
      PlatformKind.twitter,
      {
        'imgUrl': 'https://pbs.twimg.com/media/poster.jpg',
        'downloadLink': 'https://video.twimg.com/clip.mp4',
        'videoTitle': 'NASA',
        'videoDescription': 'Medicine or engineering?',
      },
      'https://x.com/NASA/status/1',
    );

    expect(r.platform, 'twitter');
    expect(r.author, 'NASA');
    expect(r.title, 'Medicine or engineering?');
    expect(r.thumbnail, 'https://pbs.twimg.com/media/poster.jpg');
    expect(r.downloads, hasLength(1));
    expect(r.downloads.first.format, 'MP4');
  });

  test('twitter: image-only post still yields a download', () {
    final r = ScrapeApiProvider.parse(
      PlatformKind.twitter,
      {
        'imgUrl': 'https://pbs.twimg.com/media/only.jpg',
        'videoTitle': 'NASA',
      },
      'https://x.com/NASA/status/2',
    );

    expect(r.downloads, hasLength(1));
    expect(r.downloads.first.isImage, isTrue);
    expect(r.downloads.first.ext, 'jpg');
  });

  test('a body with no media throws ResolveError', () {
    expect(
      () => ScrapeApiProvider.parse(
        PlatformKind.tiktok,
        {'description': 'nothing here'},
        'https://www.tiktok.com/@a/video/1',
      ),
      throwsA(isA<ResolveError>()),
    );
  });

  test('only the four social routes are claimed', () {
    const provider = ScrapeApiProvider();
    expect(provider.supports(PlatformKind.tiktok), isTrue);
    expect(provider.supports(PlatformKind.instagram), isTrue);
    expect(provider.supports(PlatformKind.facebook), isTrue);
    expect(provider.supports(PlatformKind.twitter), isTrue);
    expect(provider.supports(PlatformKind.youtube), isFalse);
    expect(provider.supports(PlatformKind.pinterest), isFalse);
  });
}
