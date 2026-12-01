import 'dart:convert';

import '../../models/media.dart';
import '../http_client.dart';
import '../platform.dart';
import 'provider.dart';

/// Every download goes through the Zavedya API (`api.zavedya.id`).
///
/// This provider replaces the on-device scrapers as the primary resolver: a
/// single authenticated POST per link, the server does the heavy lifting, and
/// the phone only downloads the ready `/api/dl` link. It covers every platform
/// the API knows (~1,800 sites) plus the dedicated YouTube routes.
///
/// Contract notes (learned the hard way):
/// - parameters (`url`, `apikey`) MUST go in the JSON body; a query string is
///   rejected with an explanatory error.
/// - a custom `User-Agent` is mandatory — the default Dart/curl UA is refused.
/// - the `aio` route REFUSES YouTube by design; YouTube goes through the
///   dedicated `ytmp4v2` (video) + `ytmp3v2` (audio) routes, merged.
/// - for the big platforms a dedicated route streams more reliably than `aio`,
///   so try it first and fall back to `aio`.
class ZavedyaApiProvider implements DownloadProvider {
  ZavedyaApiProvider({this.base = kZavedyaApiBase, this.apiKey = kZavedyaApiKey});

  final String base;
  final String apiKey;

  static const providerName = 'zavedya';

  @override
  String get name => providerName;

  /// The API knows every platform, so this provider can attempt anything.
  @override
  bool supports(PlatformKind kind) => true;

  @override
  Future<MediaResult> resolve(String url) async {
    final kind = detectPlatform(url);

    if (kind == PlatformKind.youtube) {
      return _resolveYouTube(url);
    }

    final errors = <String>[];
    for (final path in _routesFor(kind)) {
      try {
        final json = await _post(path, {'url': url});
        return _fromJson(json, url);
      } catch (e) {
        errors.add('$path: $e');
      }
    }
    throw ResolveError('api: ${errors.join(' | ')}');
  }

  /// Dedicated route first (more reliable), then the all-in-one fallback.
  List<String> _routesFor(PlatformKind kind) {
    switch (kind) {
      case PlatformKind.tiktok:
        return const ['downloader/tiktokdlv2', 'downloader/tiktokdl', 'downloader/aio'];
      case PlatformKind.instagram:
        return const ['downloader/igdlv2', 'downloader/igdl', 'downloader/aio'];
      case PlatformKind.facebook:
        return const ['downloader/facebookdlv2', 'downloader/facebookdl', 'downloader/aio'];
      case PlatformKind.twitter:
        return const ['downloader/twitterdlv2', 'downloader/twitterdl', 'downloader/aio'];
      default:
        return const ['downloader/aio'];
    }
  }

  Future<MediaResult> _resolveYouTube(String url) async {
    final errors = <String>[];
    Map<String, dynamic>? video;
    try {
      video = await _post('downloader/ytmp4v2', {'url': url, 'quality': '720'});
    } catch (e) {
      errors.add('ytmp4v2: $e');
    }
    Map<String, dynamic>? audio;
    try {
      audio = await _post('downloader/ytmp3v2', {'url': url});
    } catch (e) {
      errors.add('ytmp3v2: $e');
    }
    if (video == null && audio == null) {
      throw ResolveError('api: ${errors.join(' | ')}');
    }
    final result = _fromJson(video ?? audio!, url);
    // Merge the audio track into the video result so one card offers both.
    if (video != null && audio != null) {
      final audioDl = _downloads(audio);
      final merged = [...result.downloads];
      for (final d in audioDl) {
        if (!merged.any((e) => e.url == d.url)) merged.add(d);
      }
      return _copyWith(result, downloads: merged);
    }
    return result;
  }

  Future<Map<String, dynamic>> _post(
    String path,
    Map<String, dynamic> body,
  ) async {
    final res = await postRaw(
      '$base/$path',
      body: jsonEncode({...body, 'apikey': apiKey}),
      headers: {
        'User-Agent': kAppUA,
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      },
      timeout: const Duration(seconds: 60),
    );
    final raw = utf8.decode(res.bodyBytes);
    Map<String, dynamic>? json;
    try {
      json = jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      json = null;
    }
    // The API answers `status:error` (often with HTTP 400) — surface its
    // message instead of a bare status code.
    if (json != null && json['status'] == 'error') {
      throw ResolveError('${json['error'] ?? 'gagal'}');
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw ResolveError('balasan ${res.statusCode}');
    }
    if (json == null) throw ResolveError('balasan tidak dikenali');
    return json;
  }

  List<DownloadOption> _downloads(Map<String, dynamic> json) => parseDownloads(json);

  MediaResult _fromJson(Map<String, dynamic> json, String url) => parse(json, url);

  /// Maps one API JSON body to the app's [MediaResult]. Public + static so it
  /// is unit-testable without any network.
  static MediaResult parse(Map<String, dynamic> json, String url) {
    final downloads = parseDownloads(json);
    if (downloads.isEmpty) {
      throw ResolveError('media tidak ditemukan');
    }

    final uploader = json['uploader'] as Map<String, dynamic>? ?? const {};
    final statsRaw = json['stats'] as Map<String, dynamic>? ?? const {};
    final stats = MediaStats(
      views: _int(statsRaw['views']),
      likes: _int(statsRaw['likes']),
      comments: _int(statsRaw['comments']),
      shares: _int(statsRaw['reposts'] ?? statsRaw['shares']),
      saves: _int(statsRaw['favourites'] ?? statsRaw['saves']),
    );

    final comments = <MediaComment>[];
    final cr = json['comments'];
    if (cr is List) {
      for (final c in cr) {
        if (c is! Map) continue;
        final text = c['text']?.toString();
        if (text == null || text.isEmpty) continue;
        comments.add(MediaComment(
          text: text,
          author: c['author']?.toString() ?? 'user',
          handle: c['handle']?.toString(),
          avatar: c['avatar']?.toString(),
          likes: _int(c['likes']) ?? 0,
        ));
      }
    }

    final imageSlides = downloads
        .where((d) => d.isImage)
        .map((d) => d.url)
        .toList(growable: false);

    final durationSecs = json['duration'] is num
        ? (json['duration'] as num).toInt()
        : int.tryParse(json['duration']?.toString() ?? '');

    return MediaResult(
      platform: json['platform']?.toString() ?? platformLabel(detectPlatform(url)),
      title: (json['title']?.toString().trim().isNotEmpty ?? false)
          ? json['title'].toString()
          : 'Video',
      author: uploader['fullName']?.toString() ?? uploader['name']?.toString(),
      authorHandle: uploader['username'] != null
          ? '@${uploader['username']}'
          : (uploader['name']?.toString()),
      authorAvatar: uploader['avatar']?.toString(),
      authorUrl: uploader['url']?.toString(),
      thumbnail: json['thumbnail']?.toString(),
      slides: imageSlides,
      stats: stats.isEmpty ? null : stats,
      comments: comments,
      duration: durationSecs,
      sourceUrl: url,
      downloads: downloads,
      provider: providerName,
    );
  }

  /// Rebuilds a result with a different download list (only the field that the
  /// YouTube merge changes).
  MediaResult _copyWith(MediaResult r, {required List<DownloadOption> downloads}) =>
      MediaResult(
        platform: r.platform,
        title: r.title,
        downloads: downloads,
        author: r.author,
        authorHandle: r.authorHandle,
        authorAvatar: r.authorAvatar,
        authorUrl: r.authorUrl,
        thumbnail: r.thumbnail,
        animatedThumbnail: r.animatedThumbnail,
        slides: r.slides,
        musicTitle: r.musicTitle,
        musicUrl: r.musicUrl,
        stats: r.stats,
        comments: r.comments,
        duration: r.duration,
        sourceUrl: r.sourceUrl,
        provider: r.provider,
      );

  /// Maps the API's `downloads[]` rows (or a lone `downloadUrl`) to
  /// [DownloadOption]s.
  static List<DownloadOption> parseDownloads(Map<String, dynamic> json) {
    final rows = json['downloads'];
    final out = <DownloadOption>[];
    if (rows is List) {
      for (final r in rows) {
        if (r is! Map) continue;
        final link = r['url']?.toString();
        if (link == null || link.isEmpty) continue;
        out.add(DownloadOption(
          label: r['label']?.toString() ?? 'Download',
          url: link,
          quality: r['quality']?.toString(),
          format: r['format']?.toString(),
          watermark: r['watermark'] == true,
          size: _sizeLabel(r['size']),
        ));
      }
    }
    if (out.isEmpty) {
      final single = json['downloadUrl']?.toString();
      if (single != null && single.isNotEmpty) {
        out.add(DownloadOption(
          label: isAudio(json) ? 'Audio' : 'Download',
          url: single,
          quality: json['quality']?.toString(),
          format: json['type']?.toString(),
        ));
      }
    }
    return out;
  }

  static bool isAudio(Map<String, dynamic> json) =>
      json['kind'] == 'audio' ||
      json['type']?.toString().toLowerCase() == 'mp3';

  static int? _int(Object? v) {
    if (v is num) return v.toInt();
    return int.tryParse(v?.toString() ?? '');
  }

  static String? _sizeLabel(Object? v) {
    if (v == null) return null;
    if (v is num) return formatBytes(v.toInt());
    final s = v.toString();
    return s.isEmpty ? null : s;
  }
}
