import 'dart:convert';

import '../../models/media.dart';
import '../http_client.dart';
import '../platform.dart';
import 'provider.dart';

/// Instagram posts / reels via the public embed page. Same trick as Facebook:
/// the embed ships a bootstrap JSON with the media URLs, so no login is needed.
///
/// NOTE: Instagram serves a login wall to datacenter IPs, so this path can only
/// be exercised from a real device. It degrades to a clear error when blocked.
class InstagramProvider implements DownloadProvider {
  @override
  String get name => 'instagram';

  @override
  bool supports(PlatformKind kind) =>
      kind == PlatformKind.instagram || kind == PlatformKind.threads;

  static final _codeRe = RegExp(
    r'instagram\.com/(?:p|reel|reels|tv)/([A-Za-z0-9_-]+)',
    caseSensitive: false,
  );

  @override
  Future<MediaResult> resolve(String url) async {
    final m = _codeRe.firstMatch(url);
    if (m == null) {
      throw ResolveError('instagram: link post/reel tidak dikenali');
    }
    final code = m.group(1)!;
    final isReel = url.toLowerCase().contains('/reel');
    final kind = isReel ? 'reel' : 'p';

    final res = await getUrl(
      'https://www.instagram.com/$kind/$code/embed/captioned/',
      headers: browserHeaders(referer: 'https://www.instagram.com/'),
    );
    if (res.statusCode != 200) {
      throw ResolveError('instagram: balasan ${res.statusCode}');
    }
    final html = utf8.decode(res.bodyBytes);

    final downloads = <DownloadOption>[];
    final video = _jsonString(html, 'video_url');
    if (video != null) {
      downloads.add(DownloadOption(
        label: 'Video · MP4',
        url: video,
        quality: 'hd',
        format: 'MP4',
      ));
    }

    final images = <String>[];
    for (final match in RegExp(r'"display_url":"((?:[^"\\]|\\.)*)"').allMatches(html)) {
      final u = _decode(match.group(1)!);
      if (u != null && u.startsWith('http') && !images.contains(u)) images.add(u);
    }
    final ogImage = _meta(html, 'og:image');
    if (images.isEmpty && ogImage != null && ogImage.isNotEmpty) images.add(ogImage);

    if (video == null) {
      for (var i = 0; i < images.length; i++) {
        downloads.add(DownloadOption(
          label: images.length > 1 ? 'Foto ${i + 1}' : 'Foto',
          url: images[i],
          quality: 'image',
          format: 'JPG',
        ));
      }
    }

    if (downloads.isEmpty) {
      throw ResolveError(
        'instagram: media tidak ditemukan (post privat, atau Instagram menolak '
        'permintaan dari koneksi ini)',
      );
    }

    final identity = parseEmbed(html);
    return MediaResult(
      platform: 'instagram',
      title: _unescape(_meta(html, 'og:title')) ?? 'Instagram',
      author: identity.username ?? _unescape(_meta(html, 'og:description')),
      authorHandle: identity.username == null ? null : '@${identity.username}',
      authorAvatar: identity.avatar,
      thumbnail: images.isNotEmpty ? images.first : ogImage,
      slides: images,
      stats: identity.commentCount > 0
          ? MediaStats(comments: identity.commentCount)
          : null,
      comments: identity.comments,
      sourceUrl: url,
      downloads: downloads,
      provider: name,
    );
  }

  /// `instagram.com/p|reel|tv/<code>` -> `<code>`.
  static String? shortcode(String url) => _codeRe.firstMatch(url)?.group(1);

  /// The bits of the embed page that identify the *account*, which the plain
  /// media URLs do not carry: who posted it, their profile picture, the media
  /// id (needed for the comments endpoint) and any preview comments.
  static EmbedIdentity parseEmbed(String html) {
    final owner = RegExp(
      r'"owner"\s*:\s*\{.{0,400}?"username"\s*:\s*"([^"]+)"',
      dotAll: true,
    ).firstMatch(html)?.group(1) ??
        RegExp(
          r'"(?:xdt_shortcode_media|user)"\s*:\s*\{.{0,400}?"username"\s*:\s*"([^"]+)"',
          dotAll: true,
        ).firstMatch(html)?.group(1) ??
        RegExp(r'"username"\s*:\s*"([A-Za-z0-9_.]{2,40})"').firstMatch(html)?.group(1);
    final avatar = _jsonString(html, 'profile_pic_url_hd') ??
        _jsonString(html, 'profile_pic_url');
    final mediaId = _jsonString(html, 'media_id') ??
        RegExp(r'"pk"\s*:\s*"?([0-9]{6,})"?').firstMatch(html)?.group(1);
    final description = _unescape(_meta(html, 'og:description'));
    return EmbedIdentity(
      username: owner,
      avatar: avatar,
      mediaId: mediaId,
      commentCount: _commentCount(description),
      comments: _previewComments(html),
    );
  }

  /// "1,234 likes, 56 comments - user on Instagram" -> 56.
  static int _commentCount(String? description) {
    if (description == null) return 0;
    final m = RegExp(r'([\d.,]+)\s*(k|m)?\s*comments?', caseSensitive: false)
        .firstMatch(description);
    if (m == null) return 0;
    final raw = m.group(1)!.replaceAll(',', '');
    final value = double.tryParse(raw) ?? 0;
    final unit = (m.group(2) ?? '').toLowerCase();
    final scale = unit == 'k' ? 1000 : (unit == 'm' ? 1000000 : 1);
    return (value * scale).round();
  }

  /// The embed ships a couple of comments inline (`edge_media_preview_comment`
  /// or, in the newer page, `edge_media_to_parent_comment`); use them rather
  /// than showing nothing when the comments endpoint is blocked.
  static List<MediaComment> _previewComments(String html) {
    for (final key in const [
      'edge_media_to_parent_comment',
      'edge_media_preview_comment',
    ]) {
      final start = html.indexOf('"$key"');
      if (start < 0) continue;
      final block = _balancedObject(html, start);
      if (block == null) continue;
      final out = _commentNodes(block);
      if (out.isNotEmpty) return out;
    }
    return const [];
  }

  /// Every `{"node":{...}}` inside [block] -> text + the first username found in
  /// it (the comment's author).
  static List<MediaComment> _commentNodes(String block) {
    final out = <MediaComment>[];
    final textRe = RegExp(r'"text"\s*:\s*"((?:[^"\\]|\\.)*)"');
    final userRe = RegExp(r'"username"\s*:\s*"([^"]+)"');
    for (final node in _nodes(block)) {
      final textMatch = textRe.firstMatch(node);
      if (textMatch == null) continue;
      final text = _decode(textMatch.group(1)!);
      if (text == null || text.trim().isEmpty) continue;
      final author = userRe.firstMatch(node)?.group(1) ?? 'instagram';
      out.add(MediaComment(text: text, author: author));
      if (out.length >= 6) break;
    }
    return out;
  }

  static Iterable<String> _nodes(String block) sync* {
    var cursor = 0;
    while (true) {
      final at = block.indexOf('"node"', cursor);
      if (at < 0) return;
      final start = block.indexOf('{', at);
      if (start < 0) return;
      final node = _balancedObject(block, start);
      if (node == null) return;
      yield node;
      cursor = start + node.length;
    }
  }

  /// The JSON object literal starting at [from] (a `{`), braces balanced.
  /// Naive but enough for the flat objects Instagram embeds in its HTML.
  static String? _balancedObject(String source, int from) {
    final open = source.indexOf('{', from);
    if (open < 0) return null;
    var depth = 0;
    var inString = false;
    var escaped = false;
    for (var i = open; i < source.length; i++) {
      final c = source[i];
      if (inString) {
        if (escaped) {
          escaped = false;
        } else if (c == '\\') {
          escaped = true;
        } else if (c == '"') {
          inString = false;
        }
        continue;
      }
      if (c == '"') {
        inString = true;
      } else if (c == '{') {
        depth++;
      } else if (c == '}') {
        depth--;
        if (depth == 0) return source.substring(open, i + 1);
      }
    }
    return null;
  }

  /// `"key":"<escaped>"` -> decoded value.
  static String? _jsonString(String html, String key) {
    final m = RegExp('"$key"\\s*:\\s*"((?:[^"\\\\]|\\\\.)*)"').firstMatch(html);
    if (m == null) return null;
    return _decode(m.group(1)!);
  }

  static String? _decode(String raw) {
    try {
      final v = jsonDecode('"$raw"') as String;
      return v.isEmpty ? null : v;
    } catch (_) {
      return raw.isEmpty ? null : raw.replaceAll(r'\/', '/');
    }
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

/// Account-level facts the Instagram embed exposes, shared by the resolver and
/// the enricher (which runs for links resolved by another source).
class EmbedIdentity {
  const EmbedIdentity({
    this.username,
    this.avatar,
    this.mediaId,
    this.commentCount = 0,
    this.comments = const [],
  });

  final String? username;
  final String? avatar;
  final String? mediaId;
  final int commentCount;
  final List<MediaComment> comments;
}
