import 'dart:convert';

import '../../models/media.dart';
import '../http_client.dart';
import '../platform.dart';
import 'provider.dart';

/// Facebook video via the public video-plugin embed. The plugin page carries
/// the progressive `hd_src` / `sd_src` URLs in its bootstrap JSON, and needs no
/// login or token — so it runs on-device.
class FacebookProvider implements DownloadProvider {
  @override
  String get name => 'facebook';

  @override
  bool supports(PlatformKind kind) => kind == PlatformKind.facebook;

  /// Video permalinks, /watch, /reel and the fb.watch short links.
  static final _reelRe = RegExp(r'facebook\.com/reel/(\d+)', caseSensitive: false);
  static final _shortRe = RegExp(r'fb\.watch/([A-Za-z0-9_-]+)', caseSensitive: false);

  /// Rewrites the many Facebook URL shapes into one the plugin understands.
  static String canonical(String url) {
    final short = _shortRe.firstMatch(url);
    if (short != null) return 'https://www.facebook.com/watch/?v=${short.group(1)}';

    final reel = _reelRe.firstMatch(url);
    if (reel != null) return 'https://www.facebook.com/reel/${reel.group(1)}';

    final v = RegExp(r'[?&]v=(\d+)').firstMatch(url);
    if (v != null) return 'https://www.facebook.com/watch/?v=${v.group(1)}';

    return url;
  }

  @override
  Future<MediaResult> resolve(String url) async {
    final target = canonical(url);
    final embed = 'https://www.facebook.com/plugins/video.php'
        '?href=${Uri.encodeComponent(target)}&show_text=false&width=560';

    final res = await getUrl(
      embed,
      headers: browserHeaders(referer: 'https://www.facebook.com/'),
    );
    if (res.statusCode != 200) {
      throw ResolveError('facebook: balasan ${res.statusCode}');
    }
    final html = utf8.decode(res.bodyBytes);

    final hd = _src(html, 'hd_src');
    final sd = _src(html, 'sd_src');
    if (hd == null && sd == null) {
      throw ResolveError(
        'facebook: video tidak ditemukan (mungkin privat atau bukan video)',
      );
    }

    final downloads = <DownloadOption>[
      if (hd != null)
        DownloadOption(label: 'Video HD · MP4', url: hd, quality: 'hd', format: 'MP4'),
      if (sd != null)
        DownloadOption(label: 'Video SD · MP4', url: sd, quality: 'sd', format: 'MP4'),
    ];

    return MediaResult(
      platform: 'facebook',
      title: _unescape(_meta(html, 'og:title')) ?? 'Facebook',
      author: _unescape(_meta(html, 'og:description')),
      thumbnail: _unescape(_meta(html, 'og:image')),
      sourceUrl: url,
      downloads: downloads,
      provider: name,
    );
  }

  /// `hd_src":"https:\/\/..."` — the value is JSON-escaped in the page source.
  static String? _src(String html, String key) {
    final m = RegExp('"$key"\\s*:\\s*"((?:[^"\\\\]|\\\\.)*)"').firstMatch(html);
    final raw = m?.group(1);
    if (raw == null || raw.isEmpty) return null;
    try {
      return jsonDecode('"$raw"') as String;
    } catch (_) {
      return raw.replaceAll(r'\/', '/');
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
