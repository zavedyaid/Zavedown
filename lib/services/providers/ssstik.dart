import '../../models/media.dart';
import '../http_client.dart';
import '../platform.dart';
import 'provider.dart';

/// TikTok via ssstik.io — GET the page for its `s_tt` session token, POST the
/// link to /abc?url=dl, then read the no-watermark / music links out of the
/// returned HTML fragment.
class SsstikProvider implements DownloadProvider {
  @override
  String get name => 'ssstik.io';

  @override
  bool supports(PlatformKind kind) => kind == PlatformKind.tiktok;

  static final _tokenRe = RegExp(r"s_tt\s*=\s*'([^']+)'");
  static final _hrefRe = RegExp(r'href="([^"]+)"', caseSensitive: false);
  static final _titleRe = RegExp(r'<p[^>]*class="[^"]*maintext[^"]*"[^>]*>(.*?)</p>',
      dotAll: true, caseSensitive: false);
  static final _authorRe = RegExp(r'<h2[^>]*>(.*?)</h2>', dotAll: true, caseSensitive: false);
  static final _thumbRe = RegExp(r'class="[^"]*result_author[^"]*"[^>]*src="([^"]+)"',
      caseSensitive: false);

  @override
  Future<MediaResult> resolve(String url) async {
    final home = await getUrl(
      'https://ssstik.io/id',
      headers: browserHeaders(referer: 'https://ssstik.io/id'),
    );
    if (home.statusCode != 200) {
      throw ResolveError('ssstik tidak bisa dibuka (${home.statusCode})');
    }
    final token = _tokenRe.firstMatch(home.body)?.group(1);
    if (token == null || token.isEmpty) {
      throw ResolveError('ssstik: token tidak ditemukan');
    }

    final res = await postForm(
      'https://ssstik.io/abc?url=dl',
      {'id': url, 'locale': 'id', 'tt': token},
      headers: {
        'User-Agent': kBrowserUA,
        'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
        'HX-Request': 'true',
        'HX-Trigger': 'submit',
        'HX-Target': 'target',
        'Referer': 'https://ssstik.io/id',
        'Origin': 'https://ssstik.io',
        'Accept': '*/*',
      },
    );
    if (res.statusCode != 200) {
      throw ResolveError('ssstik gagal memproses link (${res.statusCode})');
    }
    final html = res.body;
    if (html.contains('Please paste a valid link') || html.contains('math-inline')) {
      throw ResolveError('ssstik: link tidak valid');
    }

    final downloads = <DownloadOption>[];
    String? video;
    String? music;
    for (final m in _hrefRe.allMatches(html)) {
      final href = m.group(1)!;
      if (!href.startsWith('http')) continue;
      if (href.contains('/ssstik/m/')) {
        music ??= href;
      } else if (href.contains('tikcdn.io/ssstik/') || href.contains('dl=')) {
        video ??= href;
      }
    }
    if (video != null) {
      downloads.add(DownloadOption(
        label: 'Video · tanpa watermark',
        url: video,
        quality: 'hd',
        format: 'MP4',
      ));
    }
    if (music != null) {
      downloads.add(DownloadOption(
        label: 'Audio · MP3',
        url: music,
        quality: 'mp3',
        format: 'MP3',
      ));
    }

    if (downloads.isEmpty) {
      // Photo slideshow posts expose <a class="download_slide"> entries.
      final slides = <String>[];
      for (final m in _hrefRe.allMatches(html)) {
        final href = m.group(1)!;
        if (href.contains('tikcdn.io/ssstik/') && href.contains('slide')) slides.add(href);
      }
      if (slides.isEmpty) throw ResolveError('ssstik: tidak ada link download');
      for (var i = 0; i < slides.length; i++) {
        downloads.add(DownloadOption(
          label: 'Foto ${i + 1}',
          url: slides[i],
          quality: 'image',
          format: 'JPG',
        ));
      }
    }

    final title = _clean(_titleRe.firstMatch(html)?.group(1)) ?? 'TikTok video';
    final author = _clean(_authorRe.firstMatch(html)?.group(1));
    final thumb = _thumbRe.firstMatch(html)?.group(1);

    return MediaResult(
      platform: 'tiktok',
      title: title,
      author: author,
      thumbnail: thumb,
      sourceUrl: url,
      downloads: downloads,
      provider: name,
    );
  }

  String? _clean(String? raw) {
    if (raw == null) return null;
    final text = raw
        .replaceAll(RegExp(r'<[^>]+>'), '')
        .replaceAll('&amp;', '&')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return text.isEmpty ? null : text;
  }
}
