import 'dart:convert';

import '../../models/media.dart';
import '../http_client.dart';
import '../platform.dart';
import 'provider.dart';

/// Resolves TikTok / Instagram / X / Facebook straight from the scraped
/// upstream API the Zavedya server itself calls (`api.siputzx.my.id`).
///
/// No `api.zavedya.id`, no bundled key: one GET per link, the resolver does the
/// scraping, and the phone downloads the raw CDN URL it hands back.
///
/// Routes (`?url=<post link>`):
///   tiktok      `/api/d/tiktok`        video.hd / .sd / .watermark + music
///   instagram   `/api/d/sssinstagram`  media[] (720p/1080p mp4 + audio)
///   twitter     `/api/d/twitter`       downloadLink (mp4) + imgUrl poster
///   facebook    `/api/d/facebook`      downloads[] (720p / 360p)
///
/// Every success is `{status: true, data: {...}}`; a link the resolvers cannot
/// read comes back as `{status: false, error: "..."}` (often with HTTP 503),
/// which is surfaced as a [ResolveError] instead of a bare status code.
class ScrapeApiProvider implements DownloadProvider {
  const ScrapeApiProvider({this.base = kScrapeApiBase});

  final String base;

  static const providerName = 'scrape';

  @override
  String get name => providerName;

  /// `null` when this resolver has no route for the platform.
  static String? routeFor(PlatformKind kind) {
    switch (kind) {
      case PlatformKind.tiktok:
        return 'tiktok';
      case PlatformKind.instagram:
        return 'sssinstagram';
      case PlatformKind.facebook:
        return 'facebook';
      case PlatformKind.twitter:
        return 'twitter';
      default:
        return null;
    }
  }

  @override
  bool supports(PlatformKind kind) => routeFor(kind) != null;

  @override
  Future<MediaResult> resolve(String url) async {
    final kind = detectPlatform(url);
    final route = routeFor(kind);
    if (route == null) throw ResolveError('scrape: platform tidak didukung');

    final res = await getUrl(
      '$base/api/d/$route?url=${Uri.encodeComponent(url.trim())}',
      headers: browserHeaders(extra: {'Accept': 'application/json'}),
      timeout: const Duration(seconds: 60),
    );

    Map<String, dynamic>? json;
    try {
      json = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    } catch (_) {
      json = null;
    }

    final data = json?['data'];
    if (json == null || data is! Map || json['status'] == false) {
      final message = json?['error']?.toString() ?? json?['message']?.toString();
      throw ResolveError('scrape: ${message ?? 'balasan ${res.statusCode}'}');
    }
    return parse(kind, data.cast<String, dynamic>(), url);
  }

  /// Maps one `data` object to [MediaResult]. Public + static so it is
  /// unit-testable without any network.
  static MediaResult parse(
    PlatformKind kind,
    Map<String, dynamic> data,
    String url,
  ) {
    switch (kind) {
      case PlatformKind.tiktok:
        return _tiktok(data, url);
      case PlatformKind.instagram:
        return _instagram(data, url);
      case PlatformKind.facebook:
        return _facebook(data, url);
      case PlatformKind.twitter:
        return _twitter(data, url);
      default:
        throw ResolveError('scrape: platform tidak didukung');
    }
  }

  // ---------------------------------------------------------------- tiktok ---
  static MediaResult _tiktok(Map<String, dynamic> data, String url) {
    final title = _text(data['description']) ??
        _text(data['title']) ??
        'TikTok video';
    final thumbnail = _text(data['cover']) ??
        _text(data['origin_cover']) ??
        _text(data['thumbnail']);

    final author = data['author'];
    final username = _text(data['username']) ??
        (author is Map ? _text(author['unique_id']) ?? _text(author['id']) : null) ??
        (author is String ? _text(author) : null);
    final nickname = author is Map
        ? _text(author['nickname']) ?? _text(author['full_name'])
        : null;

    final downloads = <DownloadOption>[];
    final slides = <String>[];

    // Photo / slideshow post: every frame is a still image.
    final images = data['images'];
    if (images is List && images.isNotEmpty) {
      for (var i = 0; i < images.length; i++) {
        final link = _link(images[i]);
        if (link == null) continue;
        slides.add(link);
        downloads.add(DownloadOption(
          label: images.length > 1 ? 'Foto ${i + 1}' : 'Foto',
          url: link,
          quality: 'image',
          format: _extension(link),
        ));
      }
    } else {
      final video = data['video'] is Map ? data['video'] as Map : const {};
      final hd = _link(video['hd']);
      final sd = _link(video['sd']);
      final marked = _link(video['watermark']);
      final music = _link(data['music']);

      if (hd != null) {
        downloads.add(DownloadOption(
          label: 'HD · tanpa watermark',
          url: hd,
          quality: 'hd',
          format: 'MP4',
        ));
      }
      if (marked != null) {
        downloads.add(DownloadOption(
          label: 'HD · dengan watermark',
          url: marked,
          quality: 'hd_wm',
          format: 'MP4',
          watermark: true,
        ));
      }
      if (sd != null) {
        downloads.add(DownloadOption(
          label: 'SD · tanpa watermark',
          url: sd,
          quality: 'sd',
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
    }

    if (downloads.isEmpty) {
      throw ResolveError('scrape: tidak ada link download');
    }

    final musicInfo = data['music'] is Map ? data['music'] as Map : const {};

    return MediaResult(
      platform: 'tiktok',
      title: title,
      author: nickname ?? username,
      authorHandle: username == null ? null : '@$username',
      thumbnail: thumbnail,
      slides: slides,
      musicTitle: _text(musicInfo['title']),
      musicUrl: _link(musicInfo),
      stats: MediaStats(
        views: _int(data['play_count']),
        likes: _int(data['digg_count'] ?? data['likes']),
        comments: _int(data['comment_count'] ?? data['comments']),
        shares: _int(data['share_count'] ?? data['shares']),
        saves: _int(data['collect_count'] ?? data['saves']),
      ),
      duration: _int(data['duration']),
      sourceUrl: url,
      downloads: downloads,
      provider: providerName,
    );
  }

  // ------------------------------------------------------------- instagram ---
  static MediaResult _instagram(Map<String, dynamic> data, String url) {
    final media = data['media'] is List ? data['media'] as List : const [];
    final videos = <Map>[];
    final images = <String>[];
    String? audio;

    for (final item in media) {
      if (item is! Map) continue;
      final link = _text(item['url']);
      if (link == null) continue;
      final type = (_text(item['type']) ?? '').toLowerCase();
      if (type.contains('mp4') || type == 'video') {
        videos.add(item);
      } else if (type.contains('m4a') || type.contains('mp3')) {
        audio ??= link;
      } else if (type.contains('jpg') ||
          type.contains('jpeg') ||
          type.contains('png') ||
          type.contains('webp') ||
          type.contains('image')) {
        images.add(link);
      } else if (type.isEmpty) {
        // No type: guess from the URL itself.
        if (RegExp(r'\.(jpe?g|png|webp)(\?|$)', caseSensitive: false)
            .hasMatch(link)) {
          images.add(link);
        } else {
          videos.add(item);
        }
      }
    }

    // Best quality first, so the first video option is the HD one.
    videos.sort((a, b) => (_int(b['quality']) ?? 0).compareTo(_int(a['quality']) ?? 0));

    final downloads = <DownloadOption>[];
    final slides = <String>[];

    if (videos.isEmpty && images.isNotEmpty) {
      for (var i = 0; i < images.length; i++) {
        slides.add(images[i]);
        downloads.add(DownloadOption(
          label: images.length > 1 ? 'Foto ${i + 1}' : 'Foto',
          url: images[i],
          quality: 'image',
          format: _extension(images[i]),
        ));
      }
    } else {
      for (var i = 0; i < videos.length; i++) {
        final quality = _int(videos[i]['quality']) ?? 0;
        final label =
            _text(videos[i]['label']) ?? (quality > 0 ? '${quality}p' : null);
        downloads.add(DownloadOption(
          label: i == 0
              ? 'HD · tanpa watermark'
              : '${label ?? 'Video'} · tanpa watermark',
          url: _text(videos[i]['url'])!,
          quality: i == 0 ? 'hd' : 'sd',
          format: 'MP4',
        ));
      }
      if (audio != null) {
        downloads.add(DownloadOption(
          label: 'Audio · MP3',
          url: audio,
          quality: 'mp3',
          format: 'MP3',
        ));
      }
      if (videos.length <= 1) {
        // Single reel: show its cover as the still thumbnail when reported.
        slides.addAll(images);
      }
    }

    if (downloads.isEmpty) {
      throw ResolveError('scrape: tidak ada media yang bisa diunduh');
    }

    final title = _text(data['title']) ?? _text(data['caption']);
    final username = _text(data['username']);

    return MediaResult(
      platform: 'instagram',
      title: title ?? 'Instagram',
      author: username,
      authorHandle: username == null ? null : '@$username',
      authorUrl: username == null ? null : 'https://instagram.com/$username',
      thumbnail: _text(data['thumbnail']) ??
          _text(data['cover']) ??
          _text(data['image']),
      slides: slides,
      stats: MediaStats(
        likes: _int(data['likes']),
        comments: _int(data['comments']),
        views: _int(data['views'] ?? data['play_count']),
      ),
      duration: _int(data['duration']),
      sourceUrl: url,
      downloads: downloads,
      provider: providerName,
    );
  }

  // -------------------------------------------------------------- facebook ---
  static MediaResult _facebook(Map<String, dynamic> data, String url) {
    final rows = data['downloads'];
    final downloads = <DownloadOption>[];

    if (rows is List) {
      for (final row in rows) {
        if (row is! Map) continue;
        final link = _text(row['url']);
        if (link == null) continue;
        final type = (_text(row['type']) ?? 'video').toLowerCase();
        final isAudio = type.contains('audio');
        final quality = _text(row['quality']) ?? 'Video';
        downloads.add(DownloadOption(
          label: isAudio ? 'Audio · MP3' : 'Video $quality · MP4',
          url: link,
          quality: isAudio
              ? 'mp3'
              : (quality.toLowerCase().contains('hd') ||
                      quality.contains('720') ||
                      quality.contains('1080'))
                  ? 'hd'
                  : 'sd',
          format: isAudio ? 'MP3' : 'MP4',
        ));
      }
    }

    if (downloads.isEmpty) {
      throw ResolveError('scrape: video facebook tidak ditemukan');
    }

    return MediaResult(
      platform: 'facebook',
      title: _text(data['title']) ?? 'Facebook video',
      thumbnail: _text(data['thumbnail']),
      duration: _duration(data['duration']),
      sourceUrl: url,
      downloads: downloads,
      provider: providerName,
    );
  }

  // --------------------------------------------------------------- twitter ---
  static MediaResult _twitter(Map<String, dynamic> data, String url) {
    final author = _text(data['videoTitle']);
    final body = _text(data['videoDescription']);
    final poster = _text(data['imgUrl']);
    final video = _text(data['downloadLink']);

    final downloads = <DownloadOption>[];
    if (video != null) {
      downloads.add(DownloadOption(
        label: 'Video · MP4',
        url: video,
        quality: 'hd',
        format: 'MP4',
      ));
    }
    if (downloads.isEmpty && poster != null) {
      downloads.add(DownloadOption(
        label: 'Foto',
        url: poster,
        quality: 'image',
        format: _extension(poster),
      ));
    }
    if (downloads.isEmpty) {
      throw ResolveError('scrape: tweet tidak berisi media');
    }

    return MediaResult(
      platform: 'twitter',
      title: body ?? 'Post X',
      author: author,
      authorHandle: author == null ? null : '@$author',
      thumbnail: poster,
      sourceUrl: url,
      downloads: downloads,
      provider: providerName,
    );
  }

  // ----------------------------------------------------------------- utils ---
  /// A stream entry is either a plain URL or `{url, source}` — the `url` is the
  /// resolver's CDN-friendly proxy, `source` the direct platform link.
  static String? _link(Object? raw) {
    if (raw is Map) {
      final url = raw['url'];
      if (url is String && url.trim().isNotEmpty) return url.trim();
      final source = raw['source'];
      if (source is String && source.trim().isNotEmpty) return source.trim();
      return null;
    }
    if (raw is String) {
      final value = raw.trim();
      if (value.startsWith('http')) return value;
    }
    return null;
  }

  static String? _text(Object? raw) {
    if (raw is String) {
      final value = raw.trim();
      return value.isEmpty ? null : value;
    }
    return null;
  }

  static int? _int(Object? raw) {
    if (raw is num) return raw.toInt();
    return int.tryParse(raw?.toString().trim() ?? '');
  }

  /// `"2:04"` / `"1:02:03"` / `124` -> seconds.
  static int? _duration(Object? raw) {
    if (raw is num) return raw.toInt();
    final text = _text(raw);
    if (text == null) return null;
    final parts = text.split(':').map((p) => int.tryParse(p.trim())).toList();
    if (parts.any((p) => p == null)) return null;
    var seconds = 0;
    for (final part in parts) {
      seconds = seconds * 60 + part!;
    }
    return seconds;
  }

  static String _extension(String link) {
    final lower = link.toLowerCase();
    if (lower.contains('.png')) return 'PNG';
    if (lower.contains('.webp')) return 'WEBP';
    if (lower.contains('.m4a')) return 'M4A';
    if (lower.contains('.mp3')) return 'MP3';
    return 'JPG';
  }
}
