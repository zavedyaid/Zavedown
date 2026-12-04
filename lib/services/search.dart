import 'dart:convert';

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../models/search.dart';
import 'http_client.dart';

/// Cross-platform media search, entirely on-device.
///
/// Sources that answer without a login or an API key:
///   video  -> TikTok (tikwm, best-effort) + YouTube (Invidious) + Pinterest
///   audio  -> Audius (free API, direct MP3) + YouTube (audio track)
///   foto   -> Pinterest + Wikimedia Commons + Openverse (license included)
///
/// Pinterest answers the server-rendered search page with its initial redux
/// state embedded (`__PWS_INITIAL_PROPS__`), so photos and video pins come back
/// as direct i.pinimg.com / v1.pinimg.com URLs — no resolver round-trip.
///
/// Instagram and Facebook have no anonymous search endpoint; their links stay
/// supported on the home screen, just not searchable from here.
class MediaSearch {
  const MediaSearch({this.invidiousBase = kInvidiousBase});

  final String invidiousBase;

  static const _timeout = Duration(seconds: 22);

  Future<List<SearchHit>> search(
    String query,
    SearchKind kind, {
    SearchPlatform platform = SearchPlatform.all,
  }) async =>
      (await searchDetailed(query, kind, platform: platform)).hits;

  /// Same search, but keeps the per-source outcome so the UI can say *why* a
  /// platform returned nothing (blocked by Cloudflare, timeout, …).
  Future<SearchOutcome> searchDetailed(
    String query,
    SearchKind kind, {
    SearchPlatform platform = SearchPlatform.all,
  }) async {
    final q = query.trim();
    if (q.isEmpty) {
      return const SearchOutcome(hits: [], sources: []);
    }

    final jobs = <(String, Future<List<SearchHit>>)>[];
    switch (kind) {
      case SearchKind.video:
        if (platform.allows('tiktok')) jobs.add(('tiktok', _tiktok(q)));
        if (platform.allows('youtube')) jobs.add(('youtube', _youtube(q)));
        if (platform.allows('pinterest')) {
          jobs.add(('pinterest', _pinterest(q, SearchKind.video)));
        }
      case SearchKind.audio:
        if (platform.allows('audius')) jobs.add(('audius', _audius(q)));
        if (platform.allows('youtube')) {
          jobs.add(('youtube', _youtube(q, asAudio: true)));
        }
      case SearchKind.photo:
        if (platform.allows('pinterest')) {
          jobs.add(('pinterest', _pinterest(q, SearchKind.photo)));
        }
        if (platform.allows('photo')) {
          jobs.add(('wikimedia', _commons(q)));
          jobs.add(('openverse', _openverse(q)));
        }
    }
    if (jobs.isEmpty) return const SearchOutcome(hits: [], sources: []);

    final results = await Future.wait(jobs.map((job) async {
      try {
        final hits = await job.$2;
        return SearchSourceResult(source: job.$1, hits: hits);
      } catch (e) {
        return SearchSourceResult(
          source: job.$1,
          hits: const [],
          error: _reason(e),
        );
      }
    }));

    return SearchOutcome(
      hits: [for (final r in results) ...r.hits],
      sources: results,
    );
  }

  /// Short, human explanation for a source that answered with an error.
  static String _reason(Object error) {
    if (error is HttpError) {
      final status = error.status;
      if (status == 403 || status == 401) return 'diblokir (HTTP $status)';
      if (status == 429) return 'kena limit (429)';
      if (status != null) return 'HTTP $status';
    }
    final text = error.toString();
    if (text.contains('SocketException') || text.contains('TimeoutException')) {
      return 'jaringan lambat';
    }
    return text.length > 48 ? '${text.substring(0, 45)}…' : text;
  }

  // ------------------------------------------------------------- youtube ---

  Future<List<SearchHit>> _youtube(String q, {bool asAudio = false}) async {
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
        kind: asAudio ? SearchKind.audio : SearchKind.video,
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

  // --------------------------------------------------------------- tikwm ---

  /// TikTok: tikwm's JSON API (fast, real thumbnails/counters) lalu tautan
  /// `site:tiktok.com/video` dari mesin pencari. Tidak ada WebView: hasil
  /// keduanya ditampilkan langsung di app, dan tautan mentah dilengkapi judul +
  /// cover lewat oEmbed supaya kartunya tidak kosong. Kalau dua-duanya kosong,
  /// error tikwm diteruskan biar layar bilang kenapa, bukan 0 senyap.
  Future<List<SearchHit>> _tiktok(String q) async {
    Object? tikwmError;
    try {
      final hits = await _tikwm(q);
      if (hits.isNotEmpty) return hits;
    } catch (e) {
      tikwmError = e;
    }
    final fallback = await _tiktokViaSearch(q);
    if (fallback.isNotEmpty) return fallback;
    if (tikwmError != null) throw tikwmError;
    return const [];
  }

  Future<List<SearchHit>> _tiktokViaSearch(String q) async {
    final query = Uri.encodeQueryComponent('site:tiktok.com/video $q');
    final engines = <String>[
      'https://html.duckduckgo.com/html/?q=$query',
      'https://www.bing.com/search?q=$query&count=30',
      // Bing RSS keeps the target URL readable instead of wrapping it; some
      // networks that get the bot wall on the HTML page still get this.
      'https://www.bing.com/search?q=$query&format=rss&count=30',
      'https://search.yahoo.com/search?p=$query&n=30',
    ];
    for (final url in engines) {
      try {
        final html = await _getText(url);
        final hits = tiktokLinks(html);
        if (hits.isNotEmpty) return await _withOEmbed(hits);
      } catch (_) {}
    }
    return const [];
  }

  /// A search-engine hit only knows the URL. TikTok's public oEmbed endpoint
  /// answers a post's title, author and cover without a login, so filling the
  /// cards costs one small JSON request each (capped, failures ignored).
  Future<List<SearchHit>> _withOEmbed(List<SearchHit> hits) async {
    final limited = hits.take(8).toList();
    final enriched = await Future.wait(limited.map((hit) async {
      try {
        final res = await getUrl(
          'https://www.tiktok.com/oembed?url=${Uri.encodeQueryComponent(hit.url)}',
          headers: browserHeaders(extra: {'Accept': 'application/json'}),
          timeout: const Duration(seconds: 9),
        );
        if (res.statusCode != 200) return hit;
        final json = jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
        if (json is! Map) return hit;
        final title = (json['title'] ?? '').toString().trim();
        final author = (json['author_name'] ?? '').toString().trim();
        final cover = (json['thumbnail_url'] ?? '').toString();
        return SearchHit(
          platform: hit.platform,
          kind: hit.kind,
          title: title.isEmpty ? hit.title : title,
          url: hit.url,
          author: author.isEmpty ? hit.author : author,
          thumb: cover.isEmpty ? hit.thumb : cover,
          duration: hit.duration,
          views: hit.views,
        );
      } catch (_) {
        return hit;
      }
    }));
    return [...enriched, ...hits.skip(limited.length)];
  }

  static final _tiktokUrl = RegExp(
    r'tiktok\.com/@([A-Za-z0-9_.]+)/video/(\d+)',
    caseSensitive: false,
  );
  static final _anchor = RegExp(
    r'<a\b[^>]*?href="([^"]+)"[^>]*>(.*?)</a>',
    caseSensitive: false,
    dotAll: true,
  );

  /// Pulls `tiktok.com/@user/video/<id>` links out of a search-result page.
  ///
  /// Engines never link the target directly: DuckDuckGo wraps it in
  /// `?uddg=`, Bing in `u=a1<base64>`, Yahoo in `/RU=<encoded>`, so matching
  /// the raw href (the old behaviour) found zero results even when the page
  /// was full of TikTok videos. Direct links (Bing RSS) work too.
  @visibleForTesting
  static List<SearchHit> tiktokLinks(String html) {
    final out = <SearchHit>[];
    final seen = <String>{};

    void add(String user, String id, String? title) {
      if (!seen.add(id)) return;
      final clean = (title ?? '')
          .replaceAll(RegExp(r'<[^>]+>'), ' ')
          .replaceAll(RegExp(r'&#\d+;|&amp;|&quot;|&#39;|&nbsp;'), ' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      out.add(SearchHit(
        platform: 'tiktok',
        kind: SearchKind.video,
        title: clean.length >= 4 ? clean : 'TikTok · @$user',
        url: 'https://www.tiktok.com/@$user/video/$id',
        author: user,
      ));
    }

    for (final m in _anchor.allMatches(html)) {
      final target = resolveResultUrl(m.group(1)!);
      final hit = _tiktokUrl.firstMatch(target);
      if (hit == null) continue;
      add(hit.group(1)!, hit.group(2)!, m.group(2));
      if (out.length >= 12) return out;
    }
    // Bare URLs: `<link>` in RSS, anchors whose href is plain text, and engines
    // that leave the target readable inside the redirect parameter.
    for (final m in _tiktokUrl.allMatches(html)) {
      add(m.group(1)!, m.group(2)!, null);
      if (out.length >= 12) break;
    }
    return out;
  }

  /// Turns an engine redirect into the real result URL.
  @visibleForTesting
  static String resolveResultUrl(String href) {
    var h = href.trim().replaceAll('&amp;', '&');
    if (h.startsWith('//')) h = 'https:$h';
    final uri = Uri.tryParse(h);
    if (uri == null) return h;

    // DuckDuckGo: `//duckduckgo.com/l/?uddg=<encoded target>`
    final ddg = uri.queryParameters['uddg'];
    if (ddg != null && ddg.isNotEmpty) return ddg;

    // Yahoo: `.../RU=<encoded target>/RK=...`
    final ru = RegExp(r'/RU=([^/]+)').firstMatch(h);
    if (ru != null) {
      final decoded = Uri.decodeComponent(ru.group(1)!);
      if (decoded.contains('tiktok.com')) return decoded;
    }

    // Bing: `?u=a1<base64url target>` (or a plain encoded URL).
    final u = uri.queryParameters['u'];
    if (u != null && u.isNotEmpty) {
      if (u.startsWith('a1')) {
        try {
          var b64 = u.substring(2).replaceAll('-', '+').replaceAll('_', '/');
          while (b64.length % 4 != 0) {
            b64 += '=';
          }
          return utf8.decode(base64.decode(b64));
        } catch (_) {}
      }
      if (u.startsWith('http') || u.contains('%2F')) {
        return Uri.decodeComponent(u);
      }
    }
    return h;
  }

  Future<List<SearchHit>> _tikwm(String q) async {
    Object? firstError;
    // GET first; POST to the same endpoint gets through some Cloudflare setups
    // that challenge GETs.
    for (final method in const ['GET', 'POST']) {
      try {
        final headers = browserHeaders(
          referer: 'https://www.tikwm.com/',
          extra: {
            'Accept': 'application/json, text/javascript, */*; q=0.01',
            'Origin': 'https://www.tikwm.com',
          },
        );
        final res = method == 'GET'
            ? await getUrl(
                'https://www.tikwm.com/api/feed/search'
                '?keywords=${Uri.encodeQueryComponent(q)}'
                '&count=12&cursor=0&hd=1',
                headers: headers,
                timeout: _timeout,
              )
            : await postForm(
                'https://www.tikwm.com/api/feed/search/',
                {'keywords': q, 'count': '12', 'cursor': '0', 'hd': '1'},
                headers: headers,
                timeout: _timeout,
              );
        if (res.statusCode != 200) {
          throw HttpError('tikwm balas ${res.statusCode}', res.statusCode);
        }
        final json = jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
        if (json is! Map) throw HttpError('tikwm: balasan bukan JSON');
        final code = _int(json['code']);
        if (code != 0) throw HttpError('tikwm: ${json['msg'] ?? 'kode $code'}');
        final out = _tikwmHits(json);
        if (out.isEmpty) throw HttpError('tikwm: 0 hasil');
        return out;
      } catch (e) {
        firstError ??= e;
      }
    }
    throw firstError ?? HttpError('tikwm tidak bisa dihubungi');
  }

  static List<SearchHit> _tikwmHits(Map json) {
    final data = json['data'];
    final videos = data is Map ? data['videos'] : (data is List ? data : null);
    if (videos is! List) return const [];
    final out = <SearchHit>[];
    for (final raw in videos) {
      if (raw is! Map) continue;
      final id = raw['video_id']?.toString();
      final author = raw['author'];
      final user = author is Map ? author['unique_id']?.toString() : null;
      if (id == null || id.isEmpty || user == null) continue;
      out.add(SearchHit(
        platform: 'tiktok',
        kind: SearchKind.video,
        title: (raw['title'] ?? 'TikTok').toString(),
        url: 'https://www.tiktok.com/@$user/video/$id',
        author: user,
        avatar: author is Map ? author['avatar']?.toString() : null,
        thumb: raw['cover']?.toString() ?? raw['origin_cover']?.toString(),
        duration: Duration(seconds: _int(raw['duration'])),
        views: _int(raw['play_count']),
      ));
    }
    return out;
  }

  // -------------------------------------------------------------- audius ---

  Future<List<SearchHit>> _audius(String q) async {
    final json = await _getJson(
      'https://api.audius.co/v1/tracks/search'
      '?query=${Uri.encodeQueryComponent(q)}&limit=20',
    );
    final data = json is Map ? json['data'] : null;
    if (data is! List) return const [];
    final out = <SearchHit>[];
    for (final raw in data) {
      if (raw is! Map) continue;
      final id = raw['id']?.toString();
      if (id == null || id.isEmpty) continue;
      final user = raw['user'];
      final artwork = raw['artwork'];
      out.add(SearchHit(
        platform: 'audius',
        kind: SearchKind.audio,
        title: (raw['title'] ?? 'Track').toString(),
        url: 'https://audius.co/track/$id',
        directUrl: 'https://api.audius.co/v1/tracks/$id/stream?app_name=ZaveDown',
        author: user is Map ? user['name']?.toString() : null,
        thumb: artwork is Map
            ? (artwork['480x480'] ?? artwork['150x150'])?.toString()
            : null,
        duration: Duration(seconds: _int(raw['duration'])),
      ));
    }
    return out;
  }

  // ----------------------------------------------------------- pinterest ---

  /// Pinterest answers its server-rendered search page with the whole result
  /// set embedded as redux state — no key, no login. Photo pins carry the
  /// original JPEG/PNG, video pins a plain MP4 (`V_720P`), both on i.pinimg.com.
  ///
  /// That page is ~1,4 MB. On Indonesian mobile data it often blows past the
  /// timeout, and some networks block pinterest.com outright, which used to
  /// surface as "pinterest jaringan lambat" and zero pictures. So the mirror
  /// (`kZavedownWeb/pinterest/search`) parses the page server-side and answers
  /// with ~10 KB of JSON; direct scraping stays as the fallback for when the
  /// mirror is down.
  Future<List<SearchHit>> _pinterest(String q, SearchKind kind) async {
    final kindName = kind == SearchKind.video ? 'video' : 'photo';
    try {
      // Mirror yang sudah membaca halaman dengan benar adalah jawaban final —
      // termasuk daftar kosong (query tanpa pin jenis ini). Unduh ulang 1,4 MB
      // dari HP cuma kalau mirror sendiri gagal.
      return await _pinterestViaMirror(q, kindName);
    } catch (_) {
      // Mirror down: scrape langsung, seperti sebelumnya.
    }
    final html = await _getText(
      'https://www.pinterest.com/search/pins/'
      '?q=${Uri.encodeQueryComponent(q)}&rs=typed',
    );
    final hits = parsePinterest(html, kind, query: q);
    if (hits.isEmpty) {
      throw HttpError('pinterest: halaman tanpa hasil (kemungkinan diblokir)');
    }
    return hits;
  }

  /// Mirror kecil di server sendiri: `{hits: [{title, page, image, thumb, video}]}`.
  Future<List<SearchHit>> _pinterestViaMirror(String q, String kind) async {
    final res = await getUrl(
      '$kZavedownWeb/pinterest/search'
      '?q=${Uri.encodeQueryComponent(q)}&kind=$kind',
      headers: browserHeaders(extra: {'Accept': 'application/json'}),
      timeout: _timeout,
    );
    if (res.statusCode != 200) {
      throw HttpError('pinterest balas ${res.statusCode}', res.statusCode);
    }
    return parsePinterestMirror(
      jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true)),
      kind,
    );
  }

  /// Pure: bentuk jawaban `GET /pinterest/search` di mirror ZaveDown
  /// (`{hits: [{title, page, image, thumb, video}]}`) -> [SearchHit].
  @visibleForTesting
  static List<SearchHit> parsePinterestMirror(Object? json, String kind) {
    final list = json is Map ? json['hits'] : null;
    if (list is! List) return const [];
    final out = <SearchHit>[];
    for (final raw in list) {
      if (raw is! Map) continue;
      final page = _text(raw['page']);
      final image = _text(raw['image']);
      final video = _text(raw['video']);
      final thumb = _text(raw['thumb']) ?? image;
      final title = _text(raw['title']) ?? 'Pinterest';
      if (kind == 'video') {
        if (video == null) continue;
        out.add(SearchHit(
          platform: 'pinterest',
          kind: SearchKind.video,
          title: title,
          url: page ?? video,
          directUrl: video,
          thumb: thumb,
        ));
      } else {
        if (image == null) continue;
        out.add(SearchHit(
          platform: 'pinterest',
          kind: SearchKind.photo,
          title: title,
          url: page ?? image,
          directUrl: image,
          thumb: thumb,
        ));
      }
    }
    return out;
  }

  /// Pure: parses the `__PWS_INITIAL_PROPS__` blob of a Pinterest search page.
  /// Public + static so it is testable from a saved page without any network.
  static List<SearchHit> parsePinterest(
    String html,
    SearchKind kind, {
    String query = '',
  }) {
    final match = _pwsProps.firstMatch(html);
    if (match == null) return const [];
    Map<String, dynamic> root;
    try {
      final decoded = jsonDecode(match.group(1)!);
      if (decoded is! Map<String, dynamic>) return const [];
      root = decoded;
    } catch (_) {
      return const [];
    }
    final redux = root['initialReduxState'];
    final pins = redux is Map ? redux['pins'] : null;
    if (pins is! Map) return const [];

    final out = <SearchHit>[];
    for (final raw in pins.values) {
      if (raw is! Map) continue;
      if (raw['type'] != 'pin') continue;
      final images = raw['images'];
      final thumb = images is Map
          ? _text((images['474x'] as Map?)?['url']) ??
              _text((images['236x'] as Map?)?['url'])
          : null;
      // Pinterest ships no title with most pins; label the card with the
      // search it came from instead of a wall of "Pinterest".
      final title = _text(raw['grid_title']) ??
          _text(raw['title']) ??
          (query.isEmpty ? 'Pinterest' : 'Pinterest · $query');
      final id = _text(raw['id']);
      final page = id == null ? null : 'https://www.pinterest.com/pin/$id/';

      if (kind == SearchKind.video) {
        final video = _pinterestVideo(raw['videos']);
        if (video == null) continue;
        out.add(SearchHit(
          platform: 'pinterest',
          kind: SearchKind.video,
          title: title,
          url: page ?? video,
          directUrl: video,
          thumb: thumb,
        ));
        continue;
      }

      // A video pin also carries a cover image, but asking for photos should
      // not return clips the UI then tries to open as a picture.
      if (raw['videos'] != null) continue;
      final full = images is Map ? _text((images['orig'] as Map?)?['url']) : null;
      if (full == null) continue;
      out.add(SearchHit(
        platform: 'pinterest',
        kind: SearchKind.photo,
        title: title,
        url: page ?? full,
        directUrl: full,
        thumb: thumb ?? full,
      ));
    }
    // Video pins are a minority; photos are what Pinterest search is for.
    return out.take(24).toList();
  }

  /// `videos.video_list` prefers MP4 (`V_720P`); HLS entries are playlists and
  /// would need a segment downloader, so they are only a last resort.
  static String? _pinterestVideo(Object? raw) {
    if (raw is! Map) return null;
    final list = raw['video_list'];
    if (list is! Map) return null;
    final mp4 = list.entries
        .where((e) => e.value is Map)
        .where((e) => (e.value as Map)['url']?.toString().contains('.mp4') ?? false)
        .toList();
    if (mp4.isEmpty) return null;
    mp4.sort((a, b) {
      final aw = _int((a.value as Map)['width']);
      final bw = _int((b.value as Map)['width']);
      return bw.compareTo(aw);
    });
    return _text((mp4.first.value as Map)['url']);
  }

  // ----------------------------------------------------------- openverse ---

  /// Wikimedia Commons: free, no key, and it carries the author + license in
  /// `extmetadata` — the most dependable photo source here.
  Future<List<SearchHit>> _commons(String q) async {
    final json = await _getJson(
      'https://commons.wikimedia.org/w/api.php?action=query&generator=search'
      '&gsrsearch=${Uri.encodeQueryComponent('filetype:bitmap $q')}'
      '&gsrnamespace=6&gsrlimit=20'
      '&prop=imageinfo&iiprop=url%7Cextmetadata&iiurlwidth=800&format=json',
      // Wikimedia's API policy wants a real client identity; a browser UA gets
      // throttled much faster (429).
      userAgent: 'ZaveDown/1.8 (+https://github.com/zavedyaid/zavedown)',
    );
    final query = json is Map ? json['query'] : null;
    final pages = query is Map ? query['pages'] : null;
    if (pages is! Map) return const [];
    final out = <SearchHit>[];
    for (final page in pages.values) {
      if (page is! Map) continue;
      final info = page['imageinfo'];
      if (info is! List || info.isEmpty) continue;
      final image = info.first;
      if (image is! Map) continue;
      final thumb = image['thumburl']?.toString() ?? image['url']?.toString();
      final full = image['url']?.toString() ?? thumb;
      if (full == null || !full.startsWith('http')) continue;
      final meta = image['extmetadata'];
      final artist = meta is Map ? _strip(meta['Artist']?['value']) : null;
      final license = meta is Map ? _strip(meta['LicenseShortName']?['value']) : null;
      final title = _strip(page['title']?.toString()) ?? 'Foto';
      out.add(SearchHit(
        platform: 'wikimedia',
        kind: SearchKind.photo,
        title: title.replaceFirst(RegExp(r'^File:\s*'), ''),
        url: image['descriptionurl']?.toString() ?? full,
        directUrl: full,
        author: artist,
        thumb: thumb,
        license: license,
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

  /// Fetches HTML (the Pinterest page) with the browser headers, one retry on
  /// a 429/403 — same policy as [_getJson].
  Future<String> _getText(String url) async {
    Object? lastError;
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final res = await getUrl(
          url,
          headers: browserHeaders(extra: {
            'Accept': 'text/html,application/xhtml+xml',
            'Accept-Language': 'en-US,en;q=0.9',
          }),
          timeout: _timeout,
        );
        if (res.statusCode < 200 || res.statusCode >= 300) {
          throw HttpError('Pencarian balas ${res.statusCode}', res.statusCode);
        }
        return utf8.decode(res.bodyBytes, allowMalformed: true);
      } on HttpError catch (e) {
        lastError = e;
        if (e.status != 429 && e.status != 401 && e.status != 403) rethrow;
        await Future<void>.delayed(Duration(milliseconds: 700 * (attempt + 1)));
      }
    }
    throw lastError ?? HttpError('Pencarian gagal');
  }

  Future<Object?> _getJson(String url, {String? userAgent}) async {
    // One retry: Openverse/Wikimedia answer 429/401 for a burst, then recover.
    Object? lastError;
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final res = await getUrl(
          url,
          headers: {
            ...browserHeaders(extra: {'Accept': 'application/json'}),
            if (userAgent != null) 'User-Agent': userAgent,
          },
          timeout: _timeout,
        );
        if (res.statusCode < 200 || res.statusCode >= 300) {
          throw HttpError('Pencarian balas ${res.statusCode}', res.statusCode);
        }
        return jsonDecode(utf8.decode(res.bodyBytes));
      } on HttpError catch (e) {
        lastError = e;
        if (e.status != 429 && e.status != 401 && e.status != 403) rethrow;
        await Future<void>.delayed(Duration(milliseconds: 700 * (attempt + 1)));
      }
    }
    throw lastError ?? HttpError('Pencarian gagal');
  }

  /// Strips the HTML Wikimedia puts in `extmetadata` (artist links etc.).
  static String? _strip(Object? raw) {
    if (raw == null) return null;
    final text = raw
        .toString()
        .replaceAll(RegExp(r'<[^>]*>'), '')
        .replaceAll('&amp;', '&')
        .replaceAll('&quot;', '"')
        .replaceAll('&#039;', "'")
        .trim();
    return text.isEmpty ? null : text;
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

  static String? _text(Object? raw) {
    if (raw is String) {
      final v = raw.trim();
      return v.isEmpty ? null : v;
    }
    return null;
  }

  /// The redux state Pinterest embeds in its search page.
  static final _pwsProps = RegExp(
    r'<script id="__PWS_INITIAL_PROPS__"[^>]*>(.*?)</script>',
    dotAll: true,
  );

  static int _int(Object? raw) {
    if (raw is num) return raw.toInt();
    return int.tryParse(raw?.toString().trim() ?? '') ?? 0;
  }
}
