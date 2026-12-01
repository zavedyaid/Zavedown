import 'dart:convert';

import '../../models/media.dart';
import '../http_client.dart';
import '../platform.dart';
import 'provider.dart';

/// Instagram posts / reels via the public embed page. Same trick as Facebook:
/// the embed ships a bootstrap JSON with the media URLs, so no login is needed.
///
/// NOTE: Instagram serves a login wall to datacenter IPs, so this path can only
/// be exercised from a real device. It degrades to a clear error when blocked.
class InstagramProvider implements DownloadProvider {
  @override
  String get name => 'instagram';

  @override
  bool supports(PlatformKind kind) =>
      kind == PlatformKind.instagram || kind == PlatformKind.threads;

  static final _codeRe = RegExp(
    r'instagram\.com/(?:p|reel|reels|tv)/([A-Za-z0-9_-]+)',
    caseSensitive: false,
  );

  @override
  Future<MediaResult> resolve(String url) async {
    final m = _codeRe.firstMatch(url);
    if (m == null) {
      throw ResolveError('instagram: link post/reel tidak dikenali');
    }
    final code = m.group(1)!;
    final isReel = url.toLowerCase().contains('/reel');
    final kind = isReel ? 'reel' : 'p';

    final res = await getUrl(
      'https://www.instagram.com/$kind/$code/embed/captioned/',
      headers: browserHeaders(referer: 'https://www.instagram.com/'),
    );
    if (res.statusCode != 200) {
      throw ResolveError('instagram: balasan ${res.statusCode}');
    }
    final html = utf8.decode(res.bodyBytes);

    final downloads = <DownloadOption>[];
    final video = _jsonString(html, 'video_url');
    if (video != null) {
      downloads.add(DownloadOption(
        label: 'Video · MP4',
        url: video,
        quality: 'hd',
        format: 'MP4',
      ));
    }

    final images = <String>[];
    for (final match in RegExp(r'"display_url":"((?:[^"\\]|\\.)*)"').allMatches(html)) {
      final u = _decode(match.group(1)!);
      if (u != null && u.startsWith('http') && !images.contains(u)) images.add(u);
    }
    final ogImage = _meta(html, 'og:image');
    if (images.isEmpty && ogImage != null && ogImage.isNotEmpty) images.add(ogImage);

    if (video == null) {
      for (var i = 0; i < images.length; i++) {
        downloads.add(DownloadOption(
          label: images.length > 1 ? 'Foto ${i + 1}' : 'Foto',
          url: images[i],
          quality: 'image',
          format: 'JPG',
        ));
      }
    }

    if (downloads.isEmpty) {
      throw ResolveError(
        'instagram: media tidak ditemukan (post privat, atau Instagram menolak '
        'permintaan dari koneksi ini)',
      );
    }

    return MediaResult(
      platform: 'instagram',
      title: _unescape(_meta(html, 'og:title')) ?? 'Instagram',
      author: _unescape(_meta(html, 'og:description')),
      thumbnail: images.isNotEmpty ? images.first : ogImage,
      slides: images,
      sourceUrl: url,
      downloads: downloads,
      provider: name,
    );
  }

  /// `"key":"<escaped>"` -> decoded value.
  static String? _jsonString(String html, String key) {
    final m = RegExp('"$key"\\s*:\\s*"((?:[^"\\\\]|\\\\.)*)"').firstMatch(html);
    if (m == null) return null;
    return _decode(m.group(1)!);
  }

  static String? _decode(String raw) {
    try {
      final v = jsonDecode('"$raw"') as String;
      return v.isEmpty ? null : v;
    } catch (_) {
      return raw.isEmpty ? null : raw.replaceAll(r'\/', '/');
    }
  }

  static String? _meta(String html, String property) {
    final escaped = RegExp.escape(property);
    final m = RegExp(
      '<meta[^>]+(?:property|name)="$escaped"[^>]+content="([^"]*)"',
      caseSensitive: false,
    ).firstMatch(html);
    return m?.group(1);
  }

  static String? _unescape(String? s) {
    if (s == null || s.isEmpty) return null;
    return s
        .replaceAll('&amp;', '&')
        .replaceAll('&quot;', '"')
        .replaceAll('&#039;', "'")
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>');
  }
}
