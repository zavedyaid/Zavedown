
import '../../models/media.dart';
import '../http_client.dart';
import '../platform.dart';
import 'provider.dart';

/// Dailymotion: API publik `api.dailymotion.com/video/<id>` mengembalikan
/// judul, thumbnail, dan URL stream progresif — tanpa API key.
class DailymotionProvider implements DownloadProvider {
  @override
  String get name => 'dailymotion';

  @override
  bool supports(PlatformKind kind) => kind == PlatformKind.dailymotion;

  static const _referer = 'https://www.dailymotion.com/';

  @override
  Future<MediaResult> resolve(String url) async {
    final id = _videoId(url);
    if (id == null) throw ResolveError('Link Dailymotion tidak dikenali');

    // API v1 menolak field stream tanpa role khusus; endpoint metadata player
    // ini publik dan memuat daftar qualities.
    final json = await getJson(
      'https://www.dailymotion.com/player/metadata/video/$id',
      headers: browserHeaders(),
      timeout: const Duration(seconds: 20),
    );

    final downloads = <DownloadOption>[];
    final qualities = json['qualities'];
    if (qualities is Map) {
      // Urutkan tinggi → rendah supaya opsi HD tampil dulu.
      final keys = qualities.keys.map((e) => e.toString()).toList()
        ..sort((a, b) => (int.tryParse(b) ?? 0).compareTo(int.tryParse(a) ?? 0));
      for (final key in keys) {
        final list = qualities[key];
        if (list is! List) continue;
        for (final item in list) {
          if (item is! Map) continue;
          final type = item['type']?.toString() ?? '';
          final link = item['url']?.toString() ?? '';
          if (!type.contains('mp4') || link.isEmpty) continue;
          final height = int.tryParse(key);
          downloads.add(DownloadOption(
            label: height == null ? 'Video · MP4' : 'Video · ${height}p',
            url: link,
            quality: height != null && height >= 720 ? 'hd' : 'sd',
            format: 'MP4',
            headers: browserHeaders(extra: {'Referer': _referer}),
          ));
        }
      }
    }

    if (downloads.isEmpty) {
      throw ResolveError(
          'Dailymotion cuma menyediakan HLS untuk video ini — belum bisa '
          'diunduh langsung tanpa ffmpeg');
    }

    final thumbs = json['thumbnails'];
    String? thumb;
    if (thumbs is Map) {
      for (final key in const ['720', '480', '360', '240']) {
        final u = thumbs[key]?.toString();
        if (u != null && u.isNotEmpty) {
          thumb = u;
          break;
        }
      }
    }
    final owner = json['owner'];
    final author = owner is Map ? owner['screenname']?.toString() : null;

    return MediaResult(
      platform: 'dailymotion',
      title: json['title']?.toString() ?? 'Dailymotion',
      downloads: downloads,
      author: author,
      thumbnail: thumb,
      duration: (json['duration'] as num?)?.toInt(),
      sourceUrl: url,
      provider: name,
    );
  }

  static String? _videoId(String url) {
    final uri = Uri.tryParse(url.trim());
    if (uri == null) return null;
    if (uri.host.toLowerCase().endsWith('dai.ly')) {
      final seg = uri.pathSegments.where((s) => s.isNotEmpty).toList();
      return seg.isEmpty ? null : seg.first;
    }
    final seg = uri.pathSegments;
    final i = seg.indexOf('video');
    if (i >= 0 && i + 1 < seg.length) {
      final id = seg[i + 1];
      return id.length >= 5 ? id : null;
    }
    // /embed/video/<id>
    final e = seg.indexOf('embed');
    if (e >= 0 && e + 2 < seg.length) return seg[e + 2];
    return null;
  }
}
