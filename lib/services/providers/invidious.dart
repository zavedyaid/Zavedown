import 'dart:convert';

import '../../models/media.dart';
import '../http_client.dart';
import '../platform.dart';
import 'provider.dart';
import 'youtube.dart';

/// YouTube fallback through the Invidious instance the Zavedya server uses
/// (`yt.chocolatemoo53.com`).
///
/// The on-device InnerTube resolver ([YoutubeProvider]) is tried first; this is
/// what catches a link when Android's player client gets blocked. The metadata
/// endpoint is read with `?local=true`, so every stream URL is proxied by the
/// instance (the raw googlevideo URLs are locked to its IP).
///
/// The instance reports no muxed (audio+video) stream, so the options are the
/// video-only track plus the audio track, each labelled honestly — the phone
/// has no ffmpeg to mux them.
class InvidiousProvider implements DownloadProvider {
  const InvidiousProvider({this.base = kInvidiousBase});

  final String base;

  static const providerName = 'invidious';

  @override
  String get name => providerName;

  @override
  bool supports(PlatformKind kind) => kind == PlatformKind.youtube;

  @override
  Future<MediaResult> resolve(String url) async {
    final id = YoutubeProvider.videoId(url);
    if (id == null) throw ResolveError('invidious: link video tidak dikenali');

    final res = await getUrl(
      '$base/api/v1/videos/$id?local=true',
      headers: browserHeaders(extra: {'Accept': 'application/json'}),
      timeout: const Duration(seconds: 40),
    );

    Map<String, dynamic>? json;
    try {
      json = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    } catch (_) {
      json = null;
    }
    if (json == null) {
      throw ResolveError('invidious: balasan ${res.statusCode}');
    }
    if (json['error'] != null) {
      throw ResolveError('invidious: ${json['error']}');
    }
    return parse(id, json, url);
  }

  /// Maps an Invidious `/api/v1/videos/:id?local=true` body to [MediaResult].
  /// Public + static so it is unit-testable without any network.
  static MediaResult parse(
    String id,
    Map<String, dynamic> json,
    String url,
  ) {
    final downloads = <DownloadOption>[];

    // Muxed (audio+video) streams, when the instance reports any — best first.
    final muxed = json['formatStreams'];
    if (muxed is List) {
      final rows = muxed.whereType<Map>().toList()
        ..sort((a, b) => _height(b).compareTo(_height(a)));
      for (final f in rows) {
        final link = _text(f['url']);
        if (link == null) continue;
        final label = _text(f['qualityLabel']) ?? 'Video';
        downloads.add(DownloadOption(
          label: 'Video $label · MP4',
          url: link,
          quality: _hd(label) ? 'hd' : 'sd',
          format: 'MP4',
        ));
      }
    }

    final adaptive = json['adaptiveFormats'] is List
        ? (json['adaptiveFormats'] as List).whereType<Map>().toList()
        : const <Map>[];

    // Audio track first: m4a (plays everywhere on Android), best bitrate. It is
    // the track paired with every video-only stream below.
    final audios = adaptive.where((f) {
      final type = (_text(f['type']) ?? '').toLowerCase();
      return type.startsWith('audio/') && _text(f['url']) != null;
    }).toList();
    audios.sort((a, b) {
      final aM4a = _text(a['container']) == 'm4a' ? 1 : 0;
      final bM4a = _text(b['container']) == 'm4a' ? 1 : 0;
      if (aM4a != bM4a) return bM4a.compareTo(aM4a);
      return _int(b['bitrate']).compareTo(_int(a['bitrate']));
    });
    final bestAudio = audios.isEmpty ? null : audios.first;
    final bestAudioUrl = bestAudio == null ? null : _text(bestAudio['url']);

    if (downloads.isEmpty) {
      // Video-only tracks, avc1/mp4 preferred (muxable with the AAC track),
      // best first; the downloader remuxes each one with [bestAudioUrl].
      final videos = adaptive.where((f) {
        final type = (_text(f['type']) ?? '').toLowerCase();
        return type.startsWith('video/mp4') && _text(f['url']) != null;
      }).toList()
        ..sort((a, b) => _height(b).compareTo(_height(a)));

      final seen = <int>{};
      for (final f in videos) {
        final height = _height(f);
        if (height > 0 && !seen.add(height)) continue;
        final label = height > 0 ? '${height}p' : (_text(f['qualityLabel']) ?? 'MP4');
        downloads.add(DownloadOption(
          label: bestAudioUrl == null
              ? 'Video $label · tanpa audio'
              : 'Video $label · gabung suara',
          url: _text(f['url'])!,
          quality: height >= 720 ? 'hd' : 'sd',
          format: 'MP4',
          audioUrl: bestAudioUrl,
          audioFormat: bestAudio == null
              ? null
              : (_text(bestAudio['container']) == 'm4a' ? 'M4A' : 'WEBM'),
        ));
        if (seen.length >= 4) break;
      }
    }

    if (bestAudio != null) {
      final kbps = (_int(bestAudio['bitrate']) / 1000).round();
      final m4a = _text(bestAudio['container']) == 'm4a';
      downloads.add(DownloadOption(
        label: kbps > 0 ? 'Audio · ${m4a ? 'M4A' : 'WEBM'} ${kbps}kbps' : 'Audio',
        url: _text(bestAudio['url'])!,
        quality: 'audio',
        format: m4a ? 'M4A' : 'WEBM',
      ));
    }

    if (downloads.isEmpty) {
      throw ResolveError('invidious: tidak ada stream yang bisa diunduh');
    }

    return MediaResult(
      platform: 'youtube',
      title: _text(json['title']) ?? 'YouTube',
      author: _text(json['author']),
      authorHandle: _text(json['author']),
      authorUrl: _text(json['authorUrl']),
      thumbnail: _thumbnail(json) ??
          'https://i.ytimg.com/vi/$id/hqdefault.jpg',
      duration: _int(json['lengthSeconds']),
      stats: MediaStats(
        views: _int(json['viewCount']),
        likes: _int(json['likeCount']),
      ),
      sourceUrl: url,
      downloads: downloads,
      provider: providerName,
    );
  }

  static String? _thumbnail(Map<String, dynamic> json) {
    final list = json['videoThumbnails'];
    if (list is List) {
      for (final t in list) {
        if (t is Map && _text(t['quality']) == 'maxres') return _text(t['url']);
      }
      for (final t in list.reversed) {
        if (t is Map && _text(t['url']) != null) return _text(t['url']);
      }
    }
    final id = _text(json['videoId']);
    return id == null ? null : 'https://i.ytimg.com/vi/$id/hqdefault.jpg';
  }

  /// Height in pixels — `height` is not always reported, `qualityLabel` is.
  static int _height(Map f) {
    final direct = _int(f['height']);
    if (direct > 0) return direct;
    final label = _text(f['qualityLabel']);
    if (label == null) return 0;
    return int.tryParse(label.toLowerCase().replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
  }

  static bool _hd(String label) =>
      label.contains('720') || label.contains('1080') || label.contains('1440') || label.contains('2160');

  static String? _text(Object? raw) {
    if (raw is String) {
      final value = raw.trim();
      return value.isEmpty ? null : value;
    }
    return null;
  }

  static int _int(Object? raw) {
    if (raw is num) return raw.toInt();
    return int.tryParse(raw?.toString().trim() ?? '') ?? 0;
  }
}
