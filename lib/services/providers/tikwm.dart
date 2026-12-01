import '../../models/media.dart';
import '../http_client.dart';
import '../platform.dart';
import 'provider.dart';

/// TikTok via tikwm.com — a clean JSON API that also separates the watermarked
/// stream from the clean one, and reports stats.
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
    final images = data['images'];
    if (images is List && images.isNotEmpty) {
      for (var i = 0; i < images.length; i++) {
        downloads.add(DownloadOption(
          label: 'Foto ${i + 1}',
          url: images[i].toString(),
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
        ));
      }
      if (data['play'] is String && (data['play'] as String).isNotEmpty) {
        downloads.add(DownloadOption(
          label: 'SD · tanpa watermark',
          url: data['play'],
          quality: 'sd',
          format: 'MP4',
        ));
      }
      if (data['wmplay'] is String && (data['wmplay'] as String).isNotEmpty) {
        downloads.add(DownloadOption(
          label: 'HD · dengan watermark',
          url: data['wmplay'],
          quality: 'hd_wm',
          format: 'MP4',
          watermark: true,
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
    return MediaResult(
      platform: 'tiktok',
      title: (data['title'] as String?)?.trim().isNotEmpty == true
          ? data['title'] as String
          : 'TikTok video',
      author: (author?['nickname'] ?? author?['unique_id'])?.toString(),
      thumbnail: data['cover']?.toString(),
      duration: (data['duration'] as num?)?.toInt(),
      sourceUrl: url,
      downloads: downloads,
      provider: name,
    );
  }
}
