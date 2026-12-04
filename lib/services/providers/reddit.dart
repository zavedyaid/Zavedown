import 'dart:convert';

import '../../models/media.dart';
import '../http_client.dart';
import '../platform.dart';
import 'provider.dart';

/// Reddit: post JSON-nya publik (`/comments/<id>.json`) dan sudah memuat URL
/// video/gambar langsung, jadi tidak butuh yt-dlp di server.
class RedditProvider implements DownloadProvider {
  @override
  String get name => 'reddit';

  @override
  bool supports(PlatformKind kind) => kind == PlatformKind.reddit;

  @override
  Future<MediaResult> resolve(String url) async {
    final id = _postId(url);
    if (id == null) throw ResolveError('Link Reddit tidak dikenali');

    final res = await getUrl(
      'https://www.reddit.com/comments/$id.json?raw_json=1&limit=1',
      headers: browserHeaders(),
      timeout: const Duration(seconds: 20),
    );
    if (res.statusCode != 200) {
      throw ResolveError('Reddit balas ${res.statusCode}');
    }
    final decoded = jsonDecode(utf8.decode(res.bodyBytes));
    if (decoded is! List || decoded.isEmpty) {
      throw ResolveError('Balasan Reddit tidak dikenali');
    }
    final listing = (decoded.first as Map)['data'] as Map?;
    final children = (listing?['children'] as List?) ?? const [];
    if (children.isEmpty) throw ResolveError('Post Reddit kosong');
    final post = (children.first as Map)['data'] as Map?;
    if (post == null) throw ResolveError('Post Reddit tidak terbaca');

    final title = _unescape(post['title']?.toString() ?? 'Reddit');
    final author = post['author']?.toString();
    final thumb = _imageOf(post);
    final downloads = <DownloadOption>[];
    final slides = <String>[];

    // Video native (v.redd.it) — fallback_url sudah audio+video.
    final media = post['secure_media'] ?? post['media'];
    final video = media is Map ? media['reddit_video'] : null;
    if (video is Map) {
      final fallback = video['fallback_url']?.toString();
      if (fallback != null && fallback.isNotEmpty) {
        downloads.add(DownloadOption(
          label: 'Video · HD',
          url: fallback,
          quality: 'hd',
          format: 'MP4',
          headers: browserHeaders(),
        ));
      }
      final hls = video['hls_url']?.toString();
      if (hls != null && hls.isNotEmpty && downloads.isEmpty) {
        downloads.add(DownloadOption(
          label: 'Video · HLS',
          url: hls,
          quality: 'hd',
          format: 'MP4',
          headers: browserHeaders(),
        ));
      }
    }

    // Galeri / gambar.
    final gallery = post['gallery_data'];
    final meta = post['media_metadata'];
    if (gallery is Map && meta is Map) {
      for (final item in (gallery['items'] as List?) ?? const []) {
        final mid = (item as Map)['media_id']?.toString();
        final m = mid == null ? null : meta[mid];
        if (m is! Map) continue;
        final s = m['s'];
        final u = s is Map ? (s['u'] ?? s['gif'] ?? s['mp4'])?.toString() : null;
        if (u != null && u.isNotEmpty) slides.add(_unescape(u));
      }
    }
    final direct = post['url_overridden_by_dest']?.toString() ??
        post['url']?.toString() ??
        '';
    if (slides.isEmpty &&
        direct.isNotEmpty &&
        RegExp(r'\.(jpe?g|png|webp|gif)(\?|$)', caseSensitive: false)
            .hasMatch(direct)) {
      slides.add(_unescape(direct));
    }
    for (final slide in slides) {
      downloads.add(DownloadOption(
        label: slides.length > 1 ? 'Foto · ${downloads.length + 1}/${slides.length}' : 'Foto · asli',
        url: slide,
        quality: 'image',
        format: _fmtOf(slide),
        headers: browserHeaders(),
      ));
    }
    // GIF/video eksternal (gfycat, imgur .mp4).
    if (downloads.isEmpty &&
        RegExp(r'\.(mp4|webm|m4v)(\?|$)', caseSensitive: false).hasMatch(direct)) {
      final u = _unescape(direct);
      downloads.add(DownloadOption(
        label: 'Video · MP4',
        url: u,
        quality: 'hd',
        format: 'MP4',
        headers: browserHeaders(),
      ));
    }

    if (downloads.isEmpty) {
      throw ResolveError('Post ini tidak punya media yang bisa diunduh '
          '(mungkin teks/link saja)');
    }

    return MediaResult(
      platform: 'reddit',
      title: title,
      downloads: downloads,
      author: author,
      thumbnail: thumb,
      slides: slides,
      sourceUrl: url,
      provider: name,
    );
  }

  static String? _postId(String url) {
    final uri = Uri.tryParse(url.trim());
    if (uri == null) return null;
    final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (uri.host.toLowerCase().endsWith('redd.it')) {
      return segments.isEmpty ? null : segments.first;
    }
    final i = segments.indexOf('comments');
    if (i < 0 || i + 1 >= segments.length) return null;
    return segments[i + 1];
  }

  static String? _imageOf(Map post) {
    final preview = post['preview'];
    if (preview is Map) {
      final images = preview['images'];
      if (images is List && images.isNotEmpty) {
        final src = (images.first as Map)['source'];
        if (src is Map) {
          final u = src['url']?.toString();
          if (u != null && u.isNotEmpty) return _unescape(u);
        }
      }
    }
    final t = post['thumbnail']?.toString();
    if (t != null && t.startsWith('http')) return _unescape(t);
    return null;
  }

  static String _fmtOf(String url) {
    final lower = url.toLowerCase().split('?').first;
    if (lower.endsWith('.png')) return 'PNG';
    if (lower.endsWith('.webp')) return 'WEBP';
    if (lower.endsWith('.gif')) return 'GIF';
    return 'JPG';
  }

  static String _unescape(String s) => s
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'");
}
