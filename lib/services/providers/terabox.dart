import 'dart:convert';

import '../../models/media.dart';
import '../http_client.dart';
import '../platform.dart';
import 'provider.dart';

/// TeraBox (terabox.com / 1024terabox / teraboxapp …).
///
/// The share page is server-rendered: `window.__INITIAL_STATE__` already carries
/// the share id, uk, sign, timestamp, randsk and the full file list with
/// thumbnails and sizes, so the metadata needs a single GET.
///
/// Downloading is a different story: TeraBox refuses an anonymous `dlink`
/// (`errno: -6` / `need verify_v2`), so a signed-in account cookie (`ndus=…`)
/// is required — stored in Settings, never bundled. With that cookie the
/// `/share/download` call returns the real CDN link, and that link also needs
/// the cookie + a Referer, which is why [DownloadOption.headers] exists.
class TeraboxProvider implements DownloadProvider {
  const TeraboxProvider({this.cookie = ''});

  /// `ndus=...; PANWEB=1; ...` copied from a logged-in browser.
  final String cookie;

  static const providerName = 'terabox';

  @override
  String get name => providerName;

  @override
  bool supports(PlatformKind kind) => kind == PlatformKind.terabox;

  static final _keyRe = RegExp(
    r'(?:/s/|surl=|/sharing/link\?surl=)([A-Za-z0-9_-]{6,})',
    caseSensitive: false,
  );

  /// Share key (surl) from any of the TeraBox link shapes.
  static String? shareKey(String url) {
    final m = _keyRe.firstMatch(url.trim());
    if (m != null) return m.group(1);
    // Bare key, e.g. "1LNr3tyl5pI5KUM8BecGtyQ".
    final bare = url.trim();
    return RegExp(r'^[A-Za-z0-9_-]{6,}$').hasMatch(bare) ? bare : null;
  }

  @override
  Future<MediaResult> resolve(String url) async {
    final key = shareKey(url);
    if (key == null) throw ResolveError('terabox: link tidak dikenali');

    final res = await getUrl(
      'https://www.terabox.com/s/$key',
      headers: browserHeaders(extra: {
        'Accept': 'text/html,application/xhtml+xml',
        if (cookie.isNotEmpty) 'Cookie': cookie,
      }),
      timeout: const Duration(seconds: 40),
    );
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw ResolveError('terabox: halaman balas ${res.statusCode}');
    }
    final html = utf8.decode(res.bodyBytes, allowMalformed: true);
    final share = parseShare(html, key: key);
    if (share == null) {
      throw ResolveError('terabox: share tidak ditemukan (link mati atau butuh password)');
    }

    final files = share.files.where((f) => _int(f['isdir']) == 0).toList();
    if (files.isEmpty) {
      throw ResolveError('terabox: folder kosong atau berisi sub-folder '
          '(buka file-nya langsung, bukan folder)');
    }
    if (cookie.isEmpty) {
      throw ResolveError(
        'terabox: TeraBox sekarang wajib login untuk download. Buka link-nya '
        '(judul & file kebaca), lalu tempel cookie akun TeraBox di Pengaturan '
        'supaya link unduhan bisa dibuat.',
      );
    }

    final jsToken = _jsToken(html);
    final downloads = <DownloadOption>[];
    final slides = <String>[];

    for (var i = 0; i < files.length && i < 20; i++) {
      final f = files[i];
      final link = await _dlink(share, f, jsToken: jsToken);
      if (link == null) continue;
      final ext = _ext(f['server_filename']?.toString() ?? '');
      final isImage = const {'jpg', 'jpeg', 'png', 'webp', 'gif'}.contains(ext);
      final isAudio = const {'mp3', 'm4a', 'aac', 'flac', 'wav', 'ogg'}.contains(ext);
      final size = _int(f['size']);
      if (isImage) slides.add(link);
      downloads.add(DownloadOption(
        label: isImage
            ? (files.length > 1 ? 'Foto ${i + 1}' : 'Foto')
            : isAudio
                ? 'Audio · ${ext.toUpperCase()}'
                : (files.length > 1 ? 'File ${i + 1} · ${ext.toUpperCase()}' : 'Video · ${ext.toUpperCase()}'),
        url: link,
        quality: isImage ? 'image' : (isAudio ? 'mp3' : 'hd'),
        format: ext.toUpperCase(),
        size: size > 0 ? formatBytes(size) : null,
        headers: {
          'Referer': 'https://www.terabox.com/',
          'Cookie': cookie,
        },
      ));
    }

    if (downloads.isEmpty) {
      throw ResolveError('terabox: link unduhan tidak bisa dibuat — cookie '
          'akun mungkin sudah kedaluwarsa (ambil ulang `ndus` dari browser)');
    }

    final first = files.first;
    final thumbs = first['thumbs'];
    return MediaResult(
      platform: 'terabox',
      title: (first['server_filename'] ?? 'TeraBox').toString(),
      thumbnail: _thumb(thumbs),
      slides: slides,
      duration: null,
      sourceUrl: url,
      downloads: downloads,
      provider: providerName,
    );
  }

  // -------------------------------------------------------------- page state ---

  /// Everything the share page exposes, parsed out of `__INITIAL_STATE__`.
  static TeraboxShare? parseShare(String html, {String key = ''}) {
    final json = _extractState(html);
    if (json == null) return null;
    final share = json['pinia']?['share'];
    if (share is! Map) return null;
    final info = share['shareInfo'];
    if (info is! Map) return null;
    final files = share['shareFiles'];
    if (files is! List) return null;
    return TeraboxShare(
      key: key,
      shareId: _int(info['shareid']),
      uk: _int(info['uk']),
      sign: info['sign']?.toString() ?? '',
      timestamp: _int(info['timestamp']),
      randsk: Uri.decodeFull(info['randsk']?.toString() ?? ''),
      files: files.whereType<Map>().map((f) => f.cast<String, dynamic>()).toList(),
    );
  }

  /// `window.__INITIAL_STATE__ = {…};` — brace-counted so nested objects and
  /// quotes inside strings cannot cut the JSON short.
  static Map<String, dynamic>? _extractState(String html) {
    const marker = '__INITIAL_STATE__';
    final at = html.indexOf(marker);
    if (at < 0) return null;
    final start = html.indexOf('{', at);
    if (start < 0) return null;
    var depth = 0;
    var inString = false;
    var escaped = false;
    for (var i = start; i < html.length; i++) {
      final c = html[i];
      if (inString) {
        if (escaped) {
          escaped = false;
        } else if (c == r'\') {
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
        if (depth == 0) {
          try {
            final decoded = jsonDecode(html.substring(start, i + 1));
            return decoded is Map<String, dynamic> ? decoded : null;
          } catch (_) {
            return null;
          }
        }
      }
    }
    return null;
  }

  static String? _jsToken(String html) {
    final m = RegExp(r'fn%28%22([0-9A-Fa-f]{40,})%22').firstMatch(html);
    return m?.group(1);
  }

  Future<String?> _dlink(
    TeraboxShare share,
    Map<String, dynamic> file, {
    String? jsToken,
  }) async {
    final fsId = _int(file['fs_id']);
    if (fsId == 0) return null;
    final params = {
      'sign': share.sign,
      'timestamp': '${share.timestamp}',
      'fidlist': jsonEncode(['$fsId']),
      'uk': '${share.uk}',
      'primaryid': '${share.shareId}',
      'type': 'dlink',
      'channel': 'dubox',
      'web': '1',
      'app_id': '250528',
      'clienttype': '0',
      'encrypt': '0',
      if (jsToken != null) 'jsToken': jsToken,
    };
    final query = params.entries
        .map((e) => '${e.key}=${Uri.encodeQueryComponent(e.value)}')
        .join('&');

    try {
      final res = await postForm(
        'https://www.terabox.com/share/download?$query',
        {'extra': jsonEncode({'sekey': share.randsk})},
        headers: {
          'User-Agent': kBrowserUA,
          'Referer': 'https://www.terabox.com/sharing/link?surl=${share.key}',
          'Origin': 'https://www.terabox.com',
          'Cookie': cookie,
          'Accept': 'application/json, text/plain, */*',
        },
        timeout: const Duration(seconds: 30),
      );
      if (res.statusCode != 200) return null;
      final json = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
      final list = json['list'];
      if (list is List && list.isNotEmpty) {
        final first = list.first;
        if (first is Map) {
          final dlink = first['dlink'];
          if (dlink is String && dlink.isNotEmpty) return dlink;
          if (dlink is List && dlink.isNotEmpty) return dlink.first.toString();
        }
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  static String? _thumb(Object? raw) {
    if (raw is! Map) return null;
    for (final key in const ['url3', 'url2', 'url1']) {
      final url = raw[key]?.toString();
      if (url != null && url.startsWith('http')) return url;
    }
    return null;
  }

  static String _ext(String name) {
    final dot = name.lastIndexOf('.');
    if (dot < 0 || dot == name.length - 1) return 'bin';
    return name.substring(dot + 1).toLowerCase();
  }

  static int _int(Object? raw) {
    if (raw is num) return raw.toInt();
    return int.tryParse(raw?.toString().trim() ?? '') ?? 0;
  }
}

/// Parsed share page: the signing material plus the file rows.
class TeraboxShare {
  const TeraboxShare({
    required this.key,
    required this.shareId,
    required this.uk,
    required this.sign,
    required this.timestamp,
    required this.randsk,
    required this.files,
  });

  final String key;
  final int shareId;
  final int uk;
  final String sign;
  final int timestamp;
  final String randsk;
  final List<Map<String, dynamic>> files;
}
