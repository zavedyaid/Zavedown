import '../../models/media.dart';
import '../http_client.dart';
import '../platform.dart';
import 'provider.dart';

/// Twitter / X via fxtwitter — a clean public JSON mirror of the tweet.
class FxTwitterProvider implements DownloadProvider {
  @override
  String get name => 'fxtwitter';

  @override
  bool supports(PlatformKind kind) => kind == PlatformKind.twitter;

  static final _statusRe = RegExp(r'(?:twitter\.com|x\.com)/([^/]+)/status(?:es)?/(\d+)',
      caseSensitive: false);

  @override
  Future<MediaResult> resolve(String url) async {
    final m = _statusRe.firstMatch(url);
    if (m == null) throw ResolveError('fxtwitter: link tweet tidak dikenali');
    final user = m.group(1)!;
    final id = m.group(2)!;

    final json = await getJson(
      'https://api.fxtwitter.com/$user/status/$id',
      headers: browserHeaders(extra: {'Accept': 'application/json'}),
    );
    if (json['code'] != 200 || json['tweet'] == null) {
      throw ResolveError('fxtwitter: tweet tidak ditemukan');
    }
    final tweet = json['tweet'] as Map<String, dynamic>;
    final media = tweet['media'] as Map<String, dynamic>? ?? const {};

    final downloads = <DownloadOption>[];
    final videos = media['videos'];
    if (videos is List) {
      for (var i = 0; i < videos.length; i++) {
        final v = videos[i] as Map<String, dynamic>;
        final videoUrl = v['url']?.toString();
        if (videoUrl == null || videoUrl.isEmpty) continue;
        downloads.add(DownloadOption(
          label: videos.length > 1 ? 'Video ${i + 1} · MP4' : 'Video · MP4',
          url: videoUrl,
          quality: 'hd',
          format: 'MP4',
        ));
      }
    }
    final photos = media['photos'];
    if (photos is List) {
      for (var i = 0; i < photos.length; i++) {
        final p = photos[i] as Map<String, dynamic>;
        final photoUrl = p['url']?.toString();
        if (photoUrl == null || photoUrl.isEmpty) continue;
        downloads.add(DownloadOption(
          label: photos.length > 1 ? 'Foto ${i + 1}' : 'Foto',
          url: photoUrl,
          quality: 'image',
          format: 'JPG',
        ));
      }
    }
    if (downloads.isEmpty) throw ResolveError('fxtwitter: tweet tanpa media');

    final author = tweet['author'] as Map<String, dynamic>?;
    final stats = MediaStats(
      views: (tweet['views'] as num?)?.toInt(),
      likes: (tweet['likes'] as num?)?.toInt(),
      comments: (tweet['replies'] as num?)?.toInt(),
      shares: (tweet['retweets'] as num?)?.toInt(),
    );
    return MediaResult(
      platform: 'twitter',
      title: (tweet['text'] as String?)?.trim().isNotEmpty == true
          ? tweet['text'] as String
          : 'Tweet',
      author: author?['name']?.toString() ?? author?['screen_name']?.toString(),
      authorHandle:
          author?['screen_name'] == null ? null : '@${author!['screen_name']}',
      authorAvatar: author?['avatar_url']?.toString(),
      authorUrl: author?['url']?.toString(),
      thumbnail: media['videos'] is List && (media['videos'] as List).isNotEmpty
          ? ((media['videos'] as List).first as Map)['thumbnail_url']?.toString()
          : author?['avatar_url']?.toString(),
      slides: photos is List
          ? photos
              .map((p) => (p as Map)['url']?.toString() ?? '')
              .where((u) => u.isNotEmpty)
              .toList()
          : const [],
      stats: stats,
      sourceUrl: url,
      downloads: downloads,
      provider: name,
    );
  }
}
