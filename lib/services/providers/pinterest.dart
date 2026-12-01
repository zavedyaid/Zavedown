import 'dart:convert';

import '../../models/media.dart';
import '../http_client.dart';
import '../platform.dart';
import 'provider.dart';

/// Pinterest video pins. The public pin page embeds the Apollo/React state,
/// which includes a `videoUrls` list — the 720p MP4 in it downloads directly.
/// No token, no login, so it runs on-device.
class PinterestProvider implements DownloadProvider {
  @override
  String get name => 'pinterest';

  @override
  bool supports(PlatformKind kind) => kind == PlatformKind.pinterest;

  static final _pinRe = RegExp(r'/pin/(\d+)', caseSensitive: false);
  static final _shortRe = RegExp(r'pin\.it/([A-Za-z0-9]+)', caseSensitive: false);

  @override
  Future<MediaResult> resolve(String url) async {
    if (!_pinRe.hasMatch(url) && !_shortRe.hasMatch(url)) {
      throw ResolveError('pinterest: pakai link satu pin (bukan board/profil)');
    }

    // pin.it redirects are followed automatically by the http client.
    final res = await getUrl(url, headers: browserHeaders());
    if (res.statusCode != 200) {
      throw ResolveError('pinterest: balasan ${res.statusCode}');
    }
    final html = utf8.decode(res.bodyBytes);

    final downloads = <DownloadOption>[];

    final videoUrls = _videoUrls(html);
    // Best MP4 first, then the HLS/DASH variants as a fallback.
    final mp4s = videoUrls.where((u) => u.contains('.mp4')).toList();
    for (final u in mp4s) {
      final label = _resolution(u);
      downloads.add(DownloadOption(
        label: label == null ? 'Video · MP4' : 'Video $label · MP4',
        url: u,
        quality: (label ?? '').contains('1080') || (label ?? '').contains('720') ? 'hd' : 'sd',
        format: 'MP4',
      ));
    }
    if (downloads.isEmpty) {
      for (final u in videoUrls.where((u) => u.contains('.m3u8'))) {
        downloads.add(DownloadOption(
          label: 'Video · HLS',
          url: u,
          quality: 'sd',
          format: 'M3U8',
        ));
      }
    }

    final image = _meta(html, 'og:image');
    if (downloads.isEmpty) {
      // Not a video pin — fall back to the still image.
      if (image == null || image.isEmpty) {
        throw ResolveError('pinterest: pin ini tidak punya video atau gambar');
      }
      downloads.add(DownloadOption(
        label: 'Gambar · JPG',
        url: image,
        quality: 'image',
        format: 'JPG',
      ));
    }

    return MediaResult(
      platform: 'pinterest',
      title: _unescape(_meta(html, 'og:title')) ?? 'Pinterest',
      author: _unescape(_meta(html, 'og:description')),
      thumbnail: image,
      sourceUrl: url,
      downloads: downloads,
      provider: name,
    );
  }

  /// Pulls the `videoUrls` array out of the embedded page state.
  static List<String> _videoUrls(String html) {
    final m = RegExp(r'"videoUrls"\s*:\s*(\[[^\]]*\])').firstMatch(html);
    if (m == null) return const [];
    try {
      final list = jsonDecode(m.group(1)!) as List;
      return list.map((e) => e.toString()).where((u) => u.startsWith('http')).toList();
    } catch (_) {
      return const [];
    }
  }

  /// `.../videos/mc/720p/<hash>.mp4` -> `720p`.
  static String? _resolution(String url) {
    final m = RegExp(r'/mc/([0-9]+p)/').firstMatch(url);
    return m?.group(1);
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
