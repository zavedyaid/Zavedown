import 'dart:convert';

import '../../models/media.dart';
import '../http_client.dart';
import '../platform.dart';
import 'provider.dart';

/// YouTube via the public InnerTube player endpoint, using the ANDROID_VR
/// client — the one client that still hands back direct (unciphered) stream
/// URLs without attestation. Runs entirely on the phone.
class YoutubeProvider implements DownloadProvider {
  @override
  String get name => 'youtube';

  @override
  bool supports(PlatformKind kind) => kind == PlatformKind.youtube;

  static const _endpoint = 'https://www.youtube.com/youtubei/v1/player?prettyPrint=false';
  static const _clientVersion = '1.60.19';
  static const _ua =
      'com.google.android.apps.youtube.vr.oculus/$_clientVersion (Linux; U; Android 12; GB) gzip';

  static final _patterns = <RegExp>[
    RegExp(r'youtu\.be/([A-Za-z0-9_-]{11})'),
    RegExp(r'[?&]v=([A-Za-z0-9_-]{11})'),
    RegExp(r'/shorts/([A-Za-z0-9_-]{11})'),
    RegExp(r'/embed/([A-Za-z0-9_-]{11})'),
    RegExp(r'/live/([A-Za-z0-9_-]{11})'),
  ];

  static String? videoId(String url) {
    for (final re in _patterns) {
      final m = re.firstMatch(url);
      if (m != null) return m.group(1);
    }
    return null;
  }

  @override
  Future<MediaResult> resolve(String url) async {
    final id = videoId(url);
    if (id == null) throw ResolveError('youtube: link video tidak dikenali');

    final body = jsonEncode({
      'context': {
        'client': {
          'clientName': 'ANDROID_VR',
          'clientVersion': _clientVersion,
          'hl': 'en',
          'gl': 'US',
        },
      },
      'videoId': id,
      'contentCheckOk': true,
      'racyCheckOk': true,
    });

    final res = await postRaw(
      _endpoint,
      body: body,
      headers: {
        'User-Agent': _ua,
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        'X-Goog-Api-Format-Version': '2',
      },
    );
    if (res.statusCode != 200) {
      throw ResolveError('youtube: balasan ${res.statusCode}');
    }

    Map<String, dynamic> json;
    try {
      json = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    } catch (_) {
      throw ResolveError('youtube: balasan tidak dikenali');
    }

    final status = json['playabilityStatus'] as Map<String, dynamic>? ?? const {};
    if (status['status'] != 'OK') {
      final reason = status['reason']?.toString() ?? status['status']?.toString();
      throw ResolveError('youtube: ${reason ?? 'video tidak bisa diputar'}');
    }

    final details = json['videoDetails'] as Map<String, dynamic>? ?? const {};
    final streaming = json['streamingData'] as Map<String, dynamic>? ?? const {};

    final downloads = <DownloadOption>[];

    // Progressive (video+audio in one file) — playable without muxing.
    final formats = (streaming['formats'] as List?) ?? const [];
    final progressive = formats
        .whereType<Map>()
        .where((f) => (f['url']?.toString().isNotEmpty ?? false))
        .where((f) => (f['mimeType']?.toString() ?? '').startsWith('video/'))
        .toList()
      ..sort((a, b) => ((b['height'] as num?) ?? 0).compareTo((a['height'] as num?) ?? 0));
    for (final f in progressive) {
      final label = f['qualityLabel']?.toString() ?? 'Video';
      downloads.add(DownloadOption(
        label: 'Video $label · MP4',
        url: f['url'].toString(),
        quality: label.toLowerCase().contains('720') || label.toLowerCase().contains('1080')
            ? 'hd'
            : 'sd',
        format: 'MP4',
      ));
    }

    // Audio-only track (m4a) — the best bitrate available.
    final adaptive = (streaming['adaptiveFormats'] as List?) ?? const [];
    final audios = adaptive
        .whereType<Map>()
        .where((f) => (f['url']?.toString().isNotEmpty ?? false))
        .where((f) => (f['mimeType']?.toString() ?? '').startsWith('audio/'))
        .toList()
      ..sort((a, b) =>
          ((b['bitrate'] as num?) ?? 0).compareTo((a['bitrate'] as num?) ?? 0));
    if (audios.isNotEmpty) {
      final a = audios.first;
      final kbps = (((a['bitrate'] as num?) ?? 0) / 1000).round();
      downloads.add(DownloadOption(
        label: kbps > 0 ? 'Audio · M4A ${kbps}kbps' : 'Audio · M4A',
        url: a['url'].toString(),
        quality: 'audio',
        format: 'M4A',
      ));
    }

    if (downloads.isEmpty) {
      throw ResolveError('youtube: tidak ada link yang bisa diunduh');
    }

    final thumbs = ((details['thumbnail'] as Map?)?['thumbnails'] as List?) ?? const [];
    final best = thumbs.whereType<Map>().isNotEmpty ? thumbs.whereType<Map>().last : null;
    final seconds = int.tryParse(details['lengthSeconds']?.toString() ?? '');

    return MediaResult(
      platform: 'youtube',
      title: details['title']?.toString() ?? 'YouTube',
      author: details['author']?.toString(),
      authorHandle: details['author']?.toString(),
      thumbnail: best?['url']?.toString(),
      duration: seconds,
      stats: MediaStats(
        views: int.tryParse(details['viewCount']?.toString() ?? ''),
      ),
      sourceUrl: url,
      downloads: downloads,
      provider: name,
    );
  }
}
