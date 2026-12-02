import 'dart:convert';

import '../models/media.dart';
import 'http_client.dart';
import 'providers/youtube.dart';

/// Fills the gaps a resolver leaves behind: the channel avatar, extra counters
/// and the top comments — the things TikTok shows out of the box.
///
/// Everything here is best-effort and time-boxed: a slow or blocked metadata
/// source must never turn a working download into a failure.
///
/// Sources that expose this without a login:
///   YouTube  -> the Invidious instance (channel thumbnails + /comments)
///   TikTok   -> tikwm's comment list (already fetched by [TikwmProvider])
///   X        -> fxtwitter (author avatar, already in the tweet JSON)
/// Instagram / Facebook / Pinterest / TeraBox expose neither comments nor
/// profile pictures anonymously, so those stay with the initial-letter avatar.
class MediaEnricher {
  const MediaEnricher({this.invidiousBase = kInvidiousBase, this.enabled = true});

  final String invidiousBase;
  final bool enabled;

  static const _timeout = Duration(seconds: 12);

  Future<MediaResult> enrich(MediaResult result) async {
    if (!enabled) return result;
    try {
      switch (result.platform) {
        case 'youtube':
          return await _youtube(result);
        default:
          return result;
      }
    } catch (_) {
      return result;
    }
  }

  // ---------------------------------------------------------------- youtube ---

  Future<MediaResult> _youtube(MediaResult r) async {
    final id = YoutubeProvider.videoId(r.sourceUrl ?? '');
    if (id == null) return r;

    final needsAvatar = r.authorAvatar == null || r.authorAvatar!.isEmpty;
    final needsComments = r.comments.isEmpty;

    Map<String, dynamic>? video;
    List<MediaComment> comments = const [];

    if (needsAvatar || (r.stats == null) || (r.stats!.likes ?? 0) == 0) {
      video = await _tryJson('$invidiousBase/api/v1/videos/$id');
    }
    if (needsComments) {
      comments = await _comments(id);
    }
    return applyInvidious(r, video, comments);
  }

  Future<List<MediaComment>> _comments(String id) async {
    final json = await _tryJson('$invidiousBase/api/v1/comments/$id?sort_by=top');
    return parseComments(json);
  }

  Future<Map<String, dynamic>?> _tryJson(String url) async {
    try {
      final res = await getUrl(
        url,
        headers: browserHeaders(extra: {'Accept': 'application/json'}),
        timeout: _timeout,
      );
      if (res.statusCode != 200) return null;
      final json = jsonDecode(utf8.decode(res.bodyBytes));
      return json is Map<String, dynamic> ? json : null;
    } catch (_) {
      return null;
    }
  }

  /// Pure: merges an Invidious `/videos/:id` body and a `/comments/:id` body
  /// into [r]. Split out so it is testable without any network.
  static MediaResult applyInvidious(
    MediaResult r,
    Map<String, dynamic>? video,
    List<MediaComment> comments,
  ) {
    var out = r;

    if (video != null) {
      final avatar = _bestThumb(video['authorThumbnails']);
      final likes = _int(video['likeCount']);
      final views = _int(video['viewCount']);
      final subs = _text(video['subCountText']);

      out = out.copyWith(
        authorAvatar: avatar,
        authorUrl: _text(video['authorUrl']) ??
            (_text(video['authorId']) == null
                ? null
                : 'https://youtube.com/channel/${video['authorId']}'),
        authorHandle: subs == null ? out.authorHandle : '${out.authorHandle ?? ''} · $subs',
        stats: MediaStats(
          views: views > 0 ? views : out.stats?.views,
          likes: likes > 0 ? likes : out.stats?.likes,
          comments: out.stats?.comments,
          shares: out.stats?.shares,
          saves: out.stats?.saves,
        ),
      );
    }

    if (comments.isNotEmpty) {
      out = out.copyWith(comments: comments);
    }
    return out;
  }

  static List<MediaComment> parseComments(Map<String, dynamic>? json) {
    final list = json?['comments'];
    if (list is! List) return const [];
    final out = <MediaComment>[];
    for (final raw in list) {
      if (raw is! Map) continue;
      final text = _text(raw['content']);
      if (text == null) continue;
      final author = _text(raw['author']) ?? 'user';
      out.add(MediaComment(
        text: text,
        author: author,
        handle: author.startsWith('@') ? author : null,
        avatar: _text(raw['authorThumbnail']),
        likes: _int(raw['likeCount']),
      ));
    }
    out.sort((a, b) => b.likes.compareTo(a.likes));
    return out.take(20).toList();
  }

  static String? _bestThumb(Object? raw) {
    if (raw is! List) return null;
    String? best;
    var bestWidth = -1;
    for (final t in raw) {
      if (t is! Map) continue;
      final url = _text(t['url']);
      if (url == null) continue;
      final width = _int(t['width']);
      if (width >= bestWidth) {
        best = url;
        bestWidth = width;
      }
    }
    return best;
  }

  static String? _text(Object? raw) {
    if (raw is String) {
      final v = raw.trim();
      return v.isEmpty ? null : v;
    }
    return null;
  }

  static int _int(Object? raw) {
    if (raw is num) return raw.toInt();
    return int.tryParse(raw?.toString().trim() ?? '') ?? 0;
  }
}
