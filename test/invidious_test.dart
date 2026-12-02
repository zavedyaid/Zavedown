import 'package:flutter_test/flutter_test.dart';
import 'package:zavedown/services/providers/invidious.dart';
import 'package:zavedown/services/providers/provider.dart';

/// The Invidious instance is the YouTube fallback. It reports no muxed stream,
/// so the options are the video-only track plus the audio track — both read
/// from the proxied (`?local=true`) URLs.
void main() {
  test('muxed streams are offered as-is with HD first', () {
    final r = InvidiousProvider.parse(
      'dQw4w9WgXcQ',
      {
        'title': 'Rick Astley',
        'author': 'Rick Astley',
        'lengthSeconds': 213,
        'viewCount': 1842739131,
        'likeCount': 19525958,
        'videoThumbnails': [
          {'quality': 'maxres', 'url': 'https://yt/maxres.jpg'},
        ],
        'formatStreams': [
          {'itag': 18, 'qualityLabel': '360p', 'url': 'https://yt/videoplayback?itag=18'},
          {'itag': 22, 'qualityLabel': '720p', 'url': 'https://yt/videoplayback?itag=22'},
        ],
        'adaptiveFormats': const [],
      },
      'https://youtu.be/dQw4w9WgXcQ',
    );

    expect(r.platform, 'youtube');
    expect(r.provider, 'invidious');
    expect(r.duration, 213);
    expect(r.thumbnail, 'https://yt/maxres.jpg');
    expect(r.stats?.views, 1842739131);
    expect(r.downloads, hasLength(2));
    expect(r.downloads[0].quality, 'hd');
    expect(r.downloads[0].watermark, isFalse);
  });

  test('adaptive-only body: video streams paired with the best m4a track', () {
    final r = InvidiousProvider.parse(
      'dQw4w9WgXcQ',
      {
        'title': 'Rick Astley',
        'lengthSeconds': 213,
        'videoThumbnails': const [],
        'formatStreams': const [],
        'adaptiveFormats': [
          {'itag': 137, 'qualityLabel': '1080p', 'type': 'video/mp4; codecs="avc1"', 'container': 'mp4', 'url': 'https://yt/v1080'},
          {'itag': 136, 'qualityLabel': '720p', 'type': 'video/mp4; codecs="avc1"', 'container': 'mp4', 'url': 'https://yt/v720'},
          {'itag': 134, 'qualityLabel': '360p', 'type': 'video/mp4; codecs="avc1"', 'container': 'mp4', 'url': 'https://yt/v360'},
          {'itag': 251, 'type': 'audio/webm; codecs="opus"', 'container': 'webm', 'bitrate': '136544', 'url': 'https://yt/awebm'},
          {'itag': 140, 'type': 'audio/mp4; codecs="mp4a"', 'container': 'm4a', 'bitrate': '130677', 'url': 'https://yt/am4a'},
        ],
      },
      'https://youtu.be/dQw4w9WgXcQ',
    );

    expect(r.thumbnail, 'https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg');
    expect(r.downloads, hasLength(4));
    expect(r.downloads[0].url, 'https://yt/v1080');
    // video-only stream + the audio track, remuxed on the phone at download.
    expect(r.downloads[0].label, contains('gabung suara'));
    expect(r.downloads[0].needsMux, isTrue);
    expect(r.downloads[0].audioUrl, 'https://yt/am4a');
    expect(r.downloads[1].quality, 'hd');
    expect(r.downloads[2].quality, 'sd');
    // m4a wins over the higher-bitrate webm: it plays everywhere on Android.
    expect(r.downloads.last.ext, 'm4a');
    expect(r.downloads.last.url, 'https://yt/am4a');
    expect(r.downloads.last.label, contains('131kbps'));
  });


  test('without any audio track the video says so instead of lying', () {
    final r = InvidiousProvider.parse(
      'dQw4w9WgXcQ',
      {
        'title': 'silent',
        'formatStreams': const [],
        'adaptiveFormats': [
          {'itag': 137, 'qualityLabel': '1080p', 'type': 'video/mp4; codecs="avc1"', 'container': 'mp4', 'url': 'https://yt/v1080'},
        ],
      },
      'https://youtu.be/dQw4w9WgXcQ',
    );
    expect(r.downloads.single.label, contains('tanpa audio'));
    expect(r.downloads.single.needsMux, isFalse);
  });

  test('a body with no stream throws ResolveError', () {
    expect(
      () => InvidiousProvider.parse(
        'dQw4w9WgXcQ',
        {'title': 'x', 'formatStreams': const [], 'adaptiveFormats': const []},
        'https://youtu.be/dQw4w9WgXcQ',
      ),
      throwsA(isA<ResolveError>()),
    );
  });
}
