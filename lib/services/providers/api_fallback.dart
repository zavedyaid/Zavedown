import '../../models/media.dart';
import '../http_client.dart';
import '../platform.dart';
import 'provider.dart';

/// Catch-all that asks a Zavedya-API-compatible server. It covers the platforms
/// the on-device scrapers cannot reach (YouTube, Instagram, Facebook, …) — the
/// server runs the heavy resolvers. Configured in Settings; needs an API key.
///
/// The routes take their parameters in a JSON BODY (`{"url":…,"apikey":…}`) and
/// require a custom User-Agent, so this provider POSTs rather than GETs.
class ApiFallbackProvider implements DownloadProvider {
  ApiFallbackProvider(this.base, this.key);

  final String base;
  final String key;

  @override
  String get name {
    final host = Uri.tryParse(base)?.host;
    return host == null || host.isEmpty ? 'server api' : host;
  }

  @override
  bool supports(PlatformKind kind) => true;

  String get _root => base.replaceAll(RegExp(r'/+$'), '');

  Map<String, String> get _headers => {
        'User-Agent': kAppUA,
        'Accept': 'application/json',
        'Content-Type': 'application/json',
      };

  Future<Map<String, dynamic>> _call(String endpoint, String url) => postJson(
        '$_root/v1/downloader/$endpoint',
        {
          'url': url,
          if (key.isNotEmpty) 'apikey': key,
        },
        headers: _headers,
      );

  @override
  Future<MediaResult> resolve(String url) async {
    final kind = detectPlatform(url);
    if (kind == PlatformKind.youtube) return _resolveYouTube(url);
    return _map(await _call('aio', url), url);
  }

  /// YouTube is the one family the generic route refuses, so it goes through the
  /// dedicated video + audio routes and the two are merged.
  Future<MediaResult> _resolveYouTube(String url) async {
    final downloads = <DownloadOption>[];
    MediaResult? base;
    Object? lastErr;

    for (final endpoint in ['ytmp4v2', 'ytmp3v2']) {
      try {
        final result = _map(await _call(endpoint, url), url);
        base ??= result;
        for (final d in result.downloads) {
          if (!downloads.any((e) => e.url == d.url)) downloads.add(d);
        }
      } catch (e) {
        lastErr = e;
      }
    }
    if (base == null) {
      throw ResolveError(lastErr?.toString() ?? 'YouTube tidak bisa diunduh');
    }
    return MediaResult(
      platform: 'youtube',
      title: base.title,
      author: base.author,
      thumbnail: base.thumbnail,
      duration: base.duration,
      sourceUrl: url,
      downloads: downloads,
      provider: name,
    );
  }

  MediaResult _map(Map<String, dynamic> json, String url) {
    if (json['status'] == 'error' || (json['error'] != null && json['downloads'] == null)) {
      throw ResolveError(json['error']?.toString() ?? 'Server menolak link');
    }

    final downloads = <DownloadOption>[];
    final raw = json['downloads'];
    if (raw is List) {
      for (final item in raw) {
        if (item is! Map) continue;
        final link = item['url']?.toString();
        if (link == null || link.isEmpty) continue;
        downloads.add(DownloadOption(
          label: item['label']?.toString() ?? 'Download',
          url: link,
          quality: item['quality']?.toString(),
          format: item['format']?.toString(),
          watermark: item['watermark'] == true,
          size: item['size']?.toString(),
        ));
      }
    }
    if (downloads.isEmpty && json['downloadUrl'] is String) {
      downloads.add(DownloadOption(
        label: 'Download',
        url: json['downloadUrl'],
        format: json['kind'] == 'audio' ? 'MP3' : 'MP4',
      ));
    }
    if (downloads.isEmpty) throw ResolveError('Server tidak mengembalikan link');

    final uploader = json['uploader'];
    final author = uploader is Map
        ? (uploader['fullName'] ?? uploader['name'] ?? uploader['username'])?.toString()
        : null;

    return MediaResult(
      platform: json['platform']?.toString() ?? detectPlatform(url).name,
      title: json['title']?.toString() ?? 'Media',
      author: author,
      thumbnail: json['thumbnail']?.toString(),
      duration: (json['duration'] as num?)?.toInt(),
      sourceUrl: url,
      downloads: downloads,
      provider: name,
    );
  }
}
