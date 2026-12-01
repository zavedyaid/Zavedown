import '../../models/media.dart';
import '../http_client.dart';
import '../platform.dart';
import 'provider.dart';

/// TikTok via tikwm.com — a clean JSON API that also separates the watermarked
/// stream from the clean one, reports stats, the author avatar, the music, and
/// exposes a comment list.
class TikwmProvider implements DownloadProvider {
  @override
  String get name => 'tikwm.com';

  @override
  bool supports(PlatformKind kind) => kind == PlatformKind.tiktok;

  @override
  Future<MediaResult> resolve(String url) async {
    final json = await getJson(
      'https://www.tikwm.com/api/?url=${Uri.encodeComponent(url)}&hd=1',
      headers: browserHeaders(extra: {'Accept': 'application/json'}),
    );
    if (json['code'] != 0) {
      throw ResolveError('tikwm: ${json['msg'] ?? 'gagal'}');
    }
    final data = json['data'] as Map<String, dynamic>?;
    if (data == null) throw ResolveError('tikwm: data kosong');

    final downloads = <DownloadOption>[];
    final slides = <String>[];
    final images = data['images'];
    if (images is List && images.isNotEmpty) {
      for (var i = 0; i < images.length; i++) {
        final img = images[i].toString();
        slides.add(img);
        downloads.add(DownloadOption(
          label: 'Foto ${i + 1}',
          url: img,
          quality: 'image',
          format: 'JPG',
        ));
      }
    } else {
      if (data['hdplay'] is String && (data['hdplay'] as String).isNotEmpty) {
        downloads.add(DownloadOption(
          label: 'HD · tanpa watermark',
          url: data['hdplay'],
          quality: 'hd',
          format: 'MP4',
          size: _size(data['hd_size']),
        ));
      }
      if (data['play'] is String && (data['play'] as String).isNotEmpty) {
        downloads.add(DownloadOption(
          label: 'SD · tanpa watermark',
          url: data['play'],
          quality: 'sd',
          format: 'MP4',
          size: _size(data['size']),
        ));
      }
      if (data['wmplay'] is String && (data['wmplay'] as String).isNotEmpty) {
        downloads.add(DownloadOption(
          label: 'HD · dengan watermark',
          url: data['wmplay'],
          quality: 'hd_wm',
          format: 'MP4',
          watermark: true,
          size: _size(data['wm_size']),
        ));
      }
    }
    if (data['music'] is String && (data['music'] as String).isNotEmpty) {
      downloads.add(DownloadOption(
        label: 'Audio · MP3',
        url: data['music'],
        quality: 'mp3',
        format: 'MP3',
      ));
    }
    if (downloads.isEmpty) throw ResolveError('tikwm: tidak ada link download');

    final author = data['author'] as Map<String, dynamic>?;
    final music = data['music_info'] as Map<String, dynamic>?;
    final handle = author?['unique_id']?.toString();

    return MediaResult(
      platform: 'tiktok',
      title: (data['title'] as String?)?.trim().isNotEmpty == true
          ? data['title'] as String
          : 'TikTok video',
      author: (author?['nickname'] ?? author?['unique_id'])?.toString(),
      authorHandle: handle == null ? null : '@$handle',
      authorAvatar: author?['avatar']?.toString(),
      thumbnail: data['cover']?.toString(),
      animatedThumbnail: data['ai_dynamic_cover']?.toString(),
      slides: slides,
      musicTitle: music?['title']?.toString(),
      musicUrl: music?['play']?.toString(),
      stats: MediaStats(
        views: (data['play_count'] as num?)?.toInt(),
        likes: (data['digg_count'] as num?)?.toInt(),
        comments: (data['comment_count'] as num?)?.toInt(),
        shares: (data['share_count'] as num?)?.toInt(),
        saves: (data['collect_count'] as num?)?.toInt(),
      ),
      comments: await _comments(url),
      duration: (data['duration'] as num?)?.toInt(),
      sourceUrl: url,
      downloads: downloads,
      provider: name,
    );
  }

  /// Best-effort: a failed comment fetch must never fail the whole resolve.
  Future<List<MediaComment>> _comments(String url) async {
    try {
      final json = await getJson(
        'https://www.tikwm.com/api/comment/list?url=${Uri.encodeComponent(url)}&count=20&cursor=0',
        headers: browserHeaders(extra: {'Accept': 'application/json'}),
        timeout: const Duration(seconds: 15),
      );
      final data = json['data'] as Map<String, dynamic>?;
      final list = data?['comments'];
      if (list is! List) return const [];
      final out = <MediaComment>[];
      for (final raw in list) {
        if (raw is! Map) continue;
        final user = raw['user'] as Map<String, dynamic>?;
        final text = raw['text']?.toString().trim() ?? '';
        if (text.isEmpty) continue;
        out.add(MediaComment(
          text: text,
          author: (user?['nickname'] ?? user?['unique_id'])?.toString() ?? 'user',
          handle: user?['unique_id'] == null ? null : '@${user!['unique_id']}',
          avatar: user?['avatar']?.toString(),
          likes: (raw['digg_count'] as num?)?.toInt() ?? 0,
        ));
      }
      // Top comments by like count.
      out.sort((a, b) => b.likes.compareTo(a.likes));
      return out;
    } catch (_) {
      return const [];
    }
  }

  String? _size(dynamic bytes) {
    final n = (bytes as num?)?.toInt() ?? 0;
    if (n <= 0) return null;
    return formatBytes(n);
  }
}
