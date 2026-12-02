import 'dart:convert';

import '../models/media.dart';
import 'http_client.dart';
import 'providers/instagram.dart';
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
        case 'instagram':
          return await _instagram(result);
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

  // -------------------------------------------------------------- instagram ---

  /// Instagram is resolved by another source first (siputzx), which returns the
  /// media but not who posted it. The captioned embed page carries the account,
  /// the profile picture and a couple of preview comments; the media comments
  /// endpoint is tried on top and may answer without a login. When the embed is
  /// stripped (Instagram serves a login wall to some IPs) the web profile-info
  /// endpoint is the second chance for the avatar.
  Future<MediaResult> _instagram(MediaResult r) async {
    final code = InstagramProvider.shortcode(r.sourceUrl ?? '');
    if (code == null) return r;

    var identity = const EmbedIdentity();
    for (final kind in const ['p', 'reel']) {
      try {
        final res = await getUrl(
          'https://www.instagram.com/$kind/$code/embed/captioned/',
          headers: browserHeaders(referer: 'https://www.instagram.com/'),
          timeout: _timeout,
        );
        if (res.statusCode != 200) continue;
        final parsed = InstagramProvider.parseEmbed(
          utf8.decode(res.bodyBytes, allowMalformed: true),
        );
        // Prefer the answer that actually carries an account/avatar; a wall
        // page parses to an empty identity and would hide the real one.
        if (parsed.username != null &&
            (parsed.avatar != null || parsed.comments.isNotEmpty)) {
          identity = parsed;
          break;
        }
        if (identity.username == null) identity = parsed;
      } catch (_) {}
    }

    final hasAvatar = r.authorAvatar != null && r.authorAvatar!.isNotEmpty;
    final hasHandle = (r.authorHandle ?? '').isNotEmpty;
    final username = identity.username ?? _handleOf(r);

    var avatar = hasAvatar ? r.authorAvatar : identity.avatar;
    if ((avatar == null || avatar.isEmpty) && username != null) {
      avatar = await _instagramAvatar(username);
    }

    var out = r.copyWith(
      author: r.author ?? identity.username,
      authorHandle: hasHandle
          ? r.authorHandle
          : (identity.username == null ? null : '@${identity.username}'),
      authorAvatar: avatar,
    );

    if (out.comments.isEmpty) {
      final fetched = await _instagramComments(identity.mediaId);
      final comments = fetched.isNotEmpty ? fetched : identity.comments;
      if (comments.isNotEmpty) out = out.copyWith(comments: comments);
    }

    final known = out.stats?.comments ?? 0;
    if (known == 0 && identity.commentCount > 0) {
      out = out.copyWith(
        stats: MediaStats(
          views: out.stats?.views,
          likes: out.stats?.likes,
          comments: identity.commentCount,
          shares: out.stats?.shares,
          saves: out.stats?.saves,
        ),
      );
    }
    return out;
  }

  /// `@someone` from a resolver that only filled the handle.
  static String? _handleOf(MediaResult r) {
    final h = (r.authorHandle ?? '').replaceFirst('@', '').trim();
    if (h.isNotEmpty && !h.contains(' ')) return h;
    final a = (r.author ?? '').trim();
    if (a.startsWith('@')) return a.substring(1);
    return null;
  }

  /// Profile picture via the anonymous web_profile_info endpoint (same app id
  /// the Instagram web client uses). Best-effort: null when IG answers 401.
  Future<String?> _instagramAvatar(String username) async {
    final json = await _tryJson(
      'https://i.instagram.com/api/v1/users/web_profile_info/'
      '?username=${Uri.encodeQueryComponent(username)}',
      headers: {
        ...browserHeaders(referer: 'https://www.instagram.com/$username/'),
        'x-ig-app-id': '936619743392459',
        'Accept': '*/*',
      },
    );
    final user = json?['data']?['user'];
    if (user is! Map) return null;
    final hd = _text(user['profile_pic_url_hd']) ?? _text(user['profile_pic_url']);
    return hd;
  }

  Future<List<MediaComment>> _instagramComments(String? mediaId) async {
    if (mediaId == null || mediaId.isEmpty) return const [];
    final json = await _tryJson(
      'https://i.instagram.com/api/v1/media/$mediaId/comments/'
      '?can_support_threading=true&permalink_enabled=false',
      headers: {
        ...browserHeaders(),
        'x-ig-app-id': '936619743392459',
        'Accept': 'application/json',
      },
    );
    final list = json?['comments'];
    if (list is! List) return const [];
    final out = <MediaComment>[];
    for (final raw in list) {
      if (raw is! Map) continue;
      final text = _text(raw['text']);
      if (text == null) continue;
      final user = raw['user'];
      out.add(MediaComment(
        text: text,
        author: user is Map ? _text(user['username']) ?? 'instagram' : 'instagram',
        handle: user is Map ? _text(user['username']) : null,
        avatar: user is Map ? _text(user['profile_pic_url']) : null,
        likes: _int(raw['comment_like_count']),
      ));
    }
    out.sort((a, b) => b.likes.compareTo(a.likes));
    return out.take(20).toList();
  }

  Future<List<MediaComment>> _comments(String id) async {
    final json = await _tryJson('$invidiousBase/api/v1/comments/$id?sort_by=top');
    return parseComments(json);
  }

  Future<Map<String, dynamic>?> _tryJson(
    String url, {
    Map<String, String>? headers,
  }) async {
    try {
      final res = await getUrl(
        url,
        headers: headers ??
            browserHeaders(extra: {'Accept': 'application/json'}),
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
