import 'dart:convert';

import '../models/search.dart';
import 'http_client.dart';

/// Cross-platform media search, entirely on-device.
///
/// Sources that answer without a login or an API key:
///   video / audio -> the Invidious instance (`/api/v1/search`) — YouTube is
///                    also where the audio comes from, since every hit resolves
///                    to an M4A track as well as the MP4.
///   foto          -> Openverse (Creative-Commons photos from Flickr, Wikimedia,
///                    museums …) with the license shown next to each hit.
///
/// TikTok/Instagram/Facebook search needs a logged-in session, so it is not
/// offered here rather than showing a broken tab.
class MediaSearch {
  const MediaSearch({this.invidiousBase = kInvidiousBase});

  final String invidiousBase;

  static const _timeout = Duration(seconds: 22);

  Future<List<SearchHit>> search(String query, SearchKind kind) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    switch (kind) {
      case SearchKind.video:
      case SearchKind.audio:
        return _youtube(q);
      case SearchKind.photo:
        return _openverse(q);
    }
  }

  Future<List<SearchHit>> _youtube(String q) async {
    final json = await _getJson(
      '$invidiousBase/api/v1/search?q=${Uri.encodeQueryComponent(q)}&type=video&page=1',
    );
    if (json is! List) return const [];
    final out = <SearchHit>[];
    for (final raw in json) {
      if (raw is! Map) continue;
      final id = raw['videoId']?.toString();
      if (id == null || id.isEmpty) continue;
      out.add(SearchHit(
        platform: 'youtube',
        kind: SearchKind.video,
        title: raw['title']?.toString() ?? 'YouTube',
        url: 'https://www.youtube.com/watch?v=$id',
        author: raw['author']?.toString(),
        avatar: _thumb(raw['authorThumbnails']),
        thumb: _thumb(raw['videoThumbnails']),
        duration: Duration(seconds: _int(raw['lengthSeconds'])),
        views: _int(raw['viewCount']),
      ));
    }
    return out;
  }

  Future<List<SearchHit>> _openverse(String q) async {
    final json = await _getJson(
      'https://api.openverse.org/v1/images/?q=${Uri.encodeQueryComponent(q)}'
      '&page_size=30&mature=false',
    );
    final results = json is Map ? json['results'] : null;
    if (results is! List) return const [];
    final out = <SearchHit>[];
    for (final raw in results) {
      if (raw is! Map) continue;
      final url = raw['url']?.toString();
      if (url == null || !url.startsWith('http')) continue;
      out.add(SearchHit(
        platform: 'photo',
        kind: SearchKind.photo,
        title: (raw['title'] ?? 'Foto').toString(),
        url: raw['foreign_landing_url']?.toString() ?? url,
        directUrl: url,
        author: raw['creator']?.toString(),
        thumb: raw['thumbnail']?.toString() ?? url,
        license: raw['license']?.toString(),
      ));
    }
    return out;
  }

  Future<Object?> _getJson(String url) async {
    final res = await getUrl(
      url,
      headers: browserHeaders(extra: {'Accept': 'application/json'}),
      timeout: _timeout,
    );
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw HttpError('Pencarian balas ${res.statusCode}', res.statusCode);
    }
    return jsonDecode(utf8.decode(res.bodyBytes));
  }

  static String? _thumb(Object? raw) {
    if (raw is! List) return null;
    String? best;
    var bestWidth = -1;
    for (final t in raw) {
      if (t is! Map) continue;
      final url = t['url']?.toString();
      if (url == null) continue;
      final width = _int(t['width']);
      if (width >= bestWidth) {
        best = url;
        bestWidth = width;
      }
    }
    return best;
  }

  static int _int(Object? raw) {
    if (raw is num) return raw.toInt();
    return int.tryParse(raw?.toString().trim() ?? '') ?? 0;
  }
}
