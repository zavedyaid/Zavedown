import 'package:flutter_test/flutter_test.dart';
import 'package:zavedown/models/search.dart';
import 'package:zavedown/services/providers/instagram.dart';
import 'package:zavedown/services/search.dart';

/// Pinterest answers its search page with the whole result set embedded as
/// redux state. The parser is pure, so the exact page shape is pinned here.
const _pinterestHtml = '''
<!DOCTYPE html><html><head>
<script id="__PWS_INITIAL_PROPS__" type="application/json">
{"initialReduxState":{"pins":{
  "photo1":{"type":"pin","id":"111","grid_title":"anime wallpaper",
    "images":{"orig":{"url":"https://i.pinimg.com/originals/a.jpg"},
              "474x":{"url":"https://i.pinimg.com/474x/a.jpg"}}},
  "photo2":{"type":"pin","id":"222","title":"mountain",
    "images":{"orig":{"url":"https://i.pinimg.com/originals/b.png"},
              "474x":{"url":"https://i.pinimg.com/474x/b.png"}}},
  "clip1":{"type":"pin","id":"333","grid_title":"loop clip",
    "images":{"orig":{"url":"https://i.pinimg.com/originals/c.jpg"}},
    "videos":{"video_list":{
      "V_HLSV4":{"url":"https://v1.pinimg.com/hls/c.m3u8","width":1080},
      "V_720P":{"url":"https://v1.pinimg.com/videos/c_720w.mp4","width":720}}}},
  "story1":{"type":"story","id":"444"}
}}}
</script></head><body></body></html>
''';

void main() {
  test('Pinterest photo search returns original images', () {
    final hits = MediaSearch.parsePinterest(_pinterestHtml, SearchKind.photo);

    expect(hits, hasLength(2));
    expect(hits.first.platform, 'pinterest');
    expect(hits.first.directUrl, 'https://i.pinimg.com/originals/a.jpg');
    expect(hits.first.url, 'https://www.pinterest.com/pin/111/');
    expect(hits.first.thumb, 'https://i.pinimg.com/474x/a.jpg');
    // Non-pin entries (stories) never leak into the results.
    expect(hits.map((h) => h.title), isNot(contains('444')));
  });

  test('Pinterest video search prefers the MP4 over the HLS playlist', () {
    final hits = MediaSearch.parsePinterest(_pinterestHtml, SearchKind.video);

    expect(hits, hasLength(1));
    expect(hits.single.kind, SearchKind.video);
    expect(hits.single.directUrl, 'https://v1.pinimg.com/videos/c_720w.mp4');
  });

  test('a page without the redux blob yields nothing instead of throwing', () {
    expect(MediaSearch.parsePinterest('<html>blocked</html>', SearchKind.photo),
        isEmpty);
    expect(MediaSearch.parsePinterest('<html></html>', SearchKind.video), isEmpty);
  });

  // HP tidak lagi mengunduh halaman 1,4 MB: mirror ZaveDown yang memangkasnya
  // jadi JSON kecil. Bentuk jawabannya dipatok di sini.
  test('mirror JSON keeps photo hits and drops entries without an image', () {
    final hits = MediaSearch.parsePinterestMirror({
      'hits': [
        {
          'title': 'kucing lucu',
          'page': 'https://www.pinterest.com/pin/1/',
          'image': 'https://i.pinimg.com/originals/x.jpg',
          'thumb': 'https://i.pinimg.com/474x/x.jpg',
          'video': null,
        },
        {'title': 'tanpa gambar', 'page': 'https://www.pinterest.com/pin/2/'},
      ],
    }, 'photo');

    expect(hits, hasLength(1));
    expect(hits.single.kind, SearchKind.photo);
    expect(hits.single.title, 'kucing lucu');
    expect(hits.single.url, 'https://www.pinterest.com/pin/1/');
    expect(hits.single.directUrl, 'https://i.pinimg.com/originals/x.jpg');
    expect(hits.single.thumb, 'https://i.pinimg.com/474x/x.jpg');
  });

  test('mirror JSON video hits use the MP4 and fall back to the cover', () {
    final hits = MediaSearch.parsePinterestMirror({
      'hits': [
        {
          'title': 'klip',
          'page': 'https://www.pinterest.com/pin/3/',
          'thumb': 'https://i.pinimg.com/474x/y.jpg',
          'video': 'https://v1.pinimg.com/videos/y.mp4',
        },
      ],
    }, 'video');

    expect(hits, hasLength(1));
    expect(hits.single.kind, SearchKind.video);
    expect(hits.single.directUrl, 'https://v1.pinimg.com/videos/y.mp4');
    expect(hits.single.thumb, 'https://i.pinimg.com/474x/y.jpg');
  });

  test('mirror answers that are not JSON yield nothing instead of throwing', () {
    expect(MediaSearch.parsePinterestMirror(null, 'photo'), isEmpty);
    expect(MediaSearch.parsePinterestMirror('<html>404</html>', 'photo'), isEmpty);
    expect(MediaSearch.parsePinterestMirror({'hits': 'no'}, 'video'), isEmpty);
  });

  test('filters map to the sources that can answer anonymously', () {
    expect(SearchPlatform.all.allows('pinterest'), isTrue);
    expect(SearchPlatform.tiktok.allows('youtube'), isFalse);
    expect(SearchPlatform.photo.allows('photo'), isTrue);
    expect(SearchPlatform.audio.allows('audius'), isTrue);
  });

  // The Instagram embed is the only anonymous place that names the account and
  // carries the profile picture; comments come from the media endpoint.
  test('Instagram embed gives owner, avatar, media id and comment count', () {
    const html = '''
<script>window.__additionalDataLoaded('/p/ABC123/embed/captioned/',
{"graphql":{"shortcode_media":{"owner":{"username":"nasa",
"profile_pic_url":"https://scontent.cdninstagram.com/avatar.jpg"},
"media_id":"3400123456789"}}});</script>
<meta property="og:description" content="1,234 likes, 56 comments - nasa on March 1">
''';

    final id = InstagramProvider.parseEmbed(html);
    expect(id.username, 'nasa');
    expect(id.avatar, 'https://scontent.cdninstagram.com/avatar.jpg');
    expect(id.mediaId, '3400123456789');
    expect(id.commentCount, 56);
  });

  // The modern embed page keeps everything under `xdt_shortcode_media`, with
  // comments as `edge_media_to_parent_comment` edges — that is what a phone
  // actually downloads, and the commented text carries escaped quotes.
  test('Instagram embed comments keep their author and escaped text', () {
    const html = r'''
<script type="application/json" data-sjs>
{"require":[["ScheduledServerJS"]],"xdt_shortcode_media":
{"owner":{"username":"nasa","profile_pic_url_hd":"https://cdn.test/avatar-hd.jpg"},
"edge_media_to_parent_comment":{"count":3,"edges":[
{"node":{"id":"1","text":"Keren banget!","owner":{"username":"budi"}}},
{"node":{"id":"2","text":"Wah \"mantap\"","owner":{"username":"sari"}}}]}}}
</script>
''';

    final id = InstagramProvider.parseEmbed(html);
    expect(id.username, 'nasa');
    expect(id.avatar, 'https://cdn.test/avatar-hd.jpg');
    expect(id.comments, hasLength(2));
    expect(id.comments.first.author, 'budi');
    expect(id.comments.first.text, 'Keren banget!');
    expect(id.comments[1].author, 'sari');
    expect(id.comments[1].text, 'Wah "mantap"');
  });

  test('Instagram shortcode parsing covers posts, reels and tv', () {
    expect(InstagramProvider.shortcode('https://www.instagram.com/reel/AbC-1_/'),
        'AbC-1_');
    expect(InstagramProvider.shortcode('https://www.instagram.com/p/XyZ9/'),
        'XyZ9');
    expect(InstagramProvider.shortcode('https://www.instagram.com/tv/Q1w2/'),
        'Q1w2');
    expect(InstagramProvider.shortcode('https://example.com/nope'), isNull);
  });
}
