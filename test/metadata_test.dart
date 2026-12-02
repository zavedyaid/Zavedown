import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zavedown/models/media.dart';
import 'package:zavedown/models/search.dart';
import 'package:zavedown/services/enrich.dart';
import 'package:zavedown/services/platform.dart';
import 'package:zavedown/services/providers/terabox.dart';

/// Metadata that used to be TikTok-only: the channel avatar, the top comments
/// and TeraBox share parsing.
void main() {
  group('youtube enrichment', () {
    final base = MediaResult(
      platform: 'youtube',
      title: 'Rick Astley',
      downloads: [DownloadOption(label: 'Video', url: 'https://x/v.mp4')],
      author: 'Rick Astley',
      authorHandle: 'Rick Astley',
    );

    test('takes the largest channel thumbnail and the like count', () {
      final video = {
        'authorThumbnails': [
          {'url': 'https://x/s48.jpg', 'width': 48},
          {'url': 'https://x/s160.jpg', 'width': 160},
        ],
        'likeCount': 17100000,
        'viewCount': 1600000000,
        'authorId': 'UCuAXFkgsw1L7xaCfnd5JJOw',
      };
      final out = MediaEnricher.applyInvidious(base, video, const []);
      expect(out.authorAvatar, 'https://x/s160.jpg');
      expect(out.stats?.likes, 17100000);
      expect(out.stats?.views, 1600000000);
      expect(out.authorUrl, contains('UCuAXFkgsw1L7xaCfnd5JJOw'));
    });

    test('comments keep author, avatar, likes and sort by likes', () {
      final json = {
        'comments': [
          {
            'author': '@low',
            'content': 'biasa aja',
            'authorThumbnail': 'https://x/l.jpg',
            'likeCount': 3,
          },
          {
            'author': '@top',
            'content': 'keren',
            'authorThumbnail': 'https://x/t.jpg',
            'likeCount': 900,
          },
          {'author': '@empty', 'content': '   '},
        ],
      };
      final comments = MediaEnricher.parseComments(json);
      expect(comments, hasLength(2));
      expect(comments.first.author, '@top');
      expect(comments.first.avatar, 'https://x/t.jpg');
      expect(comments.first.likes, 900);
      expect(comments.first.handle, '@top');
    });

    test('an empty body leaves the result untouched', () {
      final out = MediaEnricher.applyInvidious(base, null, const []);
      expect(out.authorAvatar, isNull);
      expect(out.comments, isEmpty);
    });
  });

  group('terabox', () {
    test('share key comes out of every link shape', () {
      expect(TeraboxProvider.shareKey('https://terabox.com/s/1LNr3tyl5pI5KUM8BecGtyQ'),
          '1LNr3tyl5pI5KUM8BecGtyQ');
      expect(
          TeraboxProvider.shareKey(
              'https://www.terabox.com/wap/share/filelist?surl=cmi8P-_NCAHAzxj7MtzZAw'),
          'cmi8P-_NCAHAzxj7MtzZAw');
      expect(TeraboxProvider.shareKey('https://1024terabox.com/s/1abcDEF123'),
          '1abcDEF123');
      expect(TeraboxProvider.shareKey('bukan link'), isNull);
    });

    test('parses the server-rendered share state', () {
      final html = File('test/fixtures/terabox_share.html').readAsStringSync();
      final share = TeraboxProvider.parseShare(html, key: 'LNr3tyl5pI5KUM8BecGtyQ');
      expect(share, isNotNull);
      expect(share!.shareId, 15018139540);
      expect(share.uk, 4400004072514);
      expect(share.sign, isNotEmpty);
      expect(share.randsk, contains('/')); // %2F decoded
      expect(share.files, hasLength(1));
      expect(share.files.first['fs_id'], '427229025274675');
      expect(share.files.first['server_filename'], endsWith('.mp4'));
    });

    test('platform detection covers the terabox mirrors', () {
      expect(detectPlatform('https://1024terabox.com/s/x'), PlatformKind.terabox);
      expect(detectPlatform('https://www.terabox.app/s/x'), PlatformKind.terabox);
      expect(detectPlatform('https://terabox.com/s/x'), PlatformKind.terabox);
    });
  });

  test('search hits format their duration', () {
    expect(
      const SearchHit(
        platform: 'youtube',
        kind: SearchKind.video,
        title: 'x',
        url: 'https://x',
        duration: Duration(minutes: 3, seconds: 7),
      ).durationLabel,
      '3:07',
    );
    expect(
      const SearchHit(
        platform: 'youtube',
        kind: SearchKind.video,
        title: 'x',
        url: 'https://x',
      ).durationLabel,
      '',
    );
  });
}
