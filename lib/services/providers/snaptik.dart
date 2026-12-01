import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:pointycastle/export.dart';

import '../../models/media.dart';
import '../http_client.dart';
import '../platform.dart';
import 'provider.dart';

/// TikTok via snaptik.app. The site gates its extract API behind a small
/// proof-of-work: POST /api/token -> an AES-CBC encrypted challenge, solve it,
/// send the answer back as the `X-Verify` header on /api/extract. Reproduced
/// here so the client can talk to the API directly.
class SnaptikProvider implements DownloadProvider {
  @override
  String get name => 'snaptik.app';

  @override
  bool supports(PlatformKind kind) => kind == PlatformKind.tiktok;

  static const _base = 'https://snaptik.app';

  /// Assembled the same way the site's JS builds it: sn4p + t1k_ + v3r1 +
  /// fy20 + 26.
  static final String _keyMaterial =
      '${_c([115, 110, 52, 112])}${_shift('s0j^')}${utf8.decode(base64.decode('djNyMQ=='))}fy20${_c([50, 54])}';

  static String _c(List<int> codes) => String.fromCharCodes(codes);
  static String _shift(String s) =>
      String.fromCharCodes(s.codeUnits.map((c) => c + 1));

  static final _ttRe = RegExp(
    r'https?://(?:www\.|vm\.|vt\.)?tiktok\.com/\S+',
    caseSensitive: false,
  );

  @override
  Future<MediaResult> resolve(String url) async {
    final link = _ttRe.firstMatch(url)?.group(0) ?? url;

    final verify = await _solveChallenge();

    final res = await getUrl(
      '$_base/api/extract?url=${Uri.encodeComponent(link)}',
      headers: browserHeaders(extra: {
        'X-Requested-With': 'XMLHttpRequest',
        'X-Verify': verify,
      }),
    );
    if (res.statusCode != 200) {
      throw ResolveError('snaptik gagal memproses link (${res.statusCode})');
    }
    Map<String, dynamic> json;
    try {
      json = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    } catch (_) {
      throw ResolveError('snaptik: balasan tidak dikenali');
    }
    if (json['success'] != true) {
      throw ResolveError('snaptik: ${json['error'] ?? 'link tidak valid'}');
    }
    final data = json['data'] as Map<String, dynamic>?;
    if (data == null) throw ResolveError('snaptik: data kosong');

    final downloads = <DownloadOption>[];
    final sd = data['downloadUrl']?.toString();
    final hdRel = data['hdDownloadUrl']?.toString();
    final hd = hdRel == null ? null : await _hdUrl(hdRel, verify);

    if (hd != null && hd.isNotEmpty) {
      downloads.add(DownloadOption(
        label: 'HD · tanpa watermark',
        url: hd,
        quality: 'hd',
        format: 'MP4',
      ));
    }
    if (sd != null && sd.isNotEmpty) {
      downloads.add(DownloadOption(
        label: 'SD · tanpa watermark',
        url: sd,
        quality: 'sd',
        format: 'MP4',
      ));
    }
    if (downloads.isEmpty) throw ResolveError('snaptik: tidak ada link download');

    final author = data['author'] as Map<String, dynamic>?;
    final stats = data['stats'] as Map<String, dynamic>?;
    final handle = author?['username']?.toString();

    return MediaResult(
      platform: 'tiktok',
      title: (data['title'] as String?)?.trim().isNotEmpty == true
          ? data['title'] as String
          : 'TikTok video',
      author: (author?['name'] ?? author?['username'])?.toString(),
      authorHandle: handle == null ? null : '@$handle',
      authorAvatar: author?['avatar']?.toString(),
      thumbnail: data['thumbnail']?.toString(),
      stats: MediaStats(
        views: (stats?['playCount'] as num?)?.toInt(),
        comments: (stats?['commentCount'] as num?)?.toInt(),
        shares: (stats?['shareCount'] as num?)?.toInt(),
      ),
      duration: (data['videoDuration'] as num?)?.toInt(),
      sourceUrl: link,
      downloads: downloads,
      provider: name,
    );
  }

  /// /api/hd returns {"error":false,"url":"…"} and also needs X-Verify.
  Future<String?> _hdUrl(String rel, String verify) async {
    try {
      final res = await getUrl(
        '$_base$rel',
        headers: browserHeaders(extra: {
          'X-Requested-With': 'XMLHttpRequest',
          'X-Verify': verify,
        }),
      );
      if (res.statusCode != 200) return null;
      final json = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
      if (json['error'] == true) return null;
      return json['url']?.toString();
    } catch (_) {
      return null;
    }
  }

  /// Fetches and solves the challenge, returning the X-Verify value.
  Future<String> _solveChallenge() async {
    final res = await postRaw(
      '$_base/api/token',
      body: '{}',
      headers: {
        'User-Agent': kBrowserUA,
        'X-Requested-With': 'XMLHttpRequest',
        'Content-Type': 'application/json',
      },
    );
    if (res.statusCode != 200) {
      throw ResolveError('snaptik: token gagal (${res.statusCode})');
    }
    final tok = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    final id = tok['id']?.toString();
    final payload = tok['p']?.toString();
    if (id == null || payload == null) throw ResolveError('snaptik: token kosong');

    final raw = base64.decode(payload);
    final iv = raw.sublist(0, 16);
    final ct = raw.sublist(16);
    final key = sha256.convert(utf8.encode('$_keyMaterial:$id')).bytes;
    final plain = _aesCbcDecrypt(ct, Uint8List.fromList(key), Uint8List.fromList(iv));

    final challenge = jsonDecode(utf8.decode(plain)) as Map<String, dynamic>;
    final e = challenge.remove('_e');
    final h = challenge.remove('_h');
    return '$id:${_answer(challenge)}:$e:$h';
  }

  static int _answer(Map<String, dynamic> c) {
    int i(String k) => (c[k] as num).toInt();
    switch (c['t']) {
      case 'b':
        return (i('a') ^ i('b')) >> i('s') & 255;
      case 'r':
        return (c['n'] as List).fold<int>(0, (s, v) => s + (v as num).toInt()) * 2 + 1;
      case 'c':
        return (c['w'] as String).codeUnitAt(i('i')) * i('m');
      case 'm':
        return (i('a') + i('b')) % 100 * i('c');
      case 'n':
        return i('a') * i('b') + i('b') * i('c') + i('c') * i('a') - i('a');
      default:
        throw ResolveError('snaptik: challenge tidak dikenali');
    }
  }

  /// AES-256-CBC decrypt + PKCS#7 unpad, matching WebCrypto's behaviour.
  static Uint8List _aesCbcDecrypt(Uint8List ct, Uint8List key, Uint8List iv) {
    final cipher = CBCBlockCipher(AESEngine())
      ..init(false, ParametersWithIV(KeyParameter(key), iv));
    final out = Uint8List(ct.length);
    for (var off = 0; off < ct.length; off += 16) {
      cipher.processBlock(ct, off, out, off);
    }
    final pad = out[out.length - 1];
    if (pad < 1 || pad > 16) return out;
    return Uint8List.sublistView(out, 0, out.length - pad);
  }
}
