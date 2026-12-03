import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'http_client.dart';

/// Satu lagu di poster: teks yang dicari + hasil pencarian (judul, artis, cover).
class PosterTrack {
  PosterTrack({
    required this.query,
    required this.title,
    required this.artist,
    this.cover,
    this.duration = 0,
    this.found = false,
    this.source = '-',
    double? progress,
  }) : progress =
            progress ?? (0.22 + Random(query.hashCode).nextDouble() * 0.5);

  final String query;
  final String title;
  final String artist;

  /// Cover 600x600 (JPEG/PNG). Null = kartu pakai gradasi.
  final Uint8List? cover;
  final int duration;
  final bool found;
  final String source;

  /// Posisi progres bar di kartu (0..1).
  final double progress;

  String get durationLabel => fmtTime(seconds);

  /// Durasi efektif (fallback 3:25 biar kartu tidak kosong).
  int get seconds => duration > 0 ? duration : 205;
}

/// "3:25"
String fmtTime(num seconds) {
  final s = max(0, seconds.round());
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}

class _Hit {
  _Hit({
    required this.title,
    required this.artist,
    required this.duration,
    required this.covers,
    required this.source,
  });
  final String title;
  final String artist;
  final int duration;
  final List<String> covers;
  final String source;
}

/// Cari lagu + cover di iTunes (tanpa API key) dan Deezer sebagai cadangan.
/// Semua jalan di HP — tidak ada server di tengah.
class MusicSearch {
  const MusicSearch();

  static const _timeout = Duration(seconds: 12);

  Future<PosterTrack> resolve(String query) async {
    final q = query.trim();
    if (q.isEmpty) return PosterTrack(query: q, title: q, artist: '');

    for (final provider in <Future<List<_Hit>> Function(String)>[
      _itunes,
      _deezer,
    ]) {
      try {
        final hit = _best(q, await provider(q));
        if (hit == null) continue;
        final cover = await _image(hit.covers);
        return PosterTrack(
          query: q,
          title: hit.title,
          artist: hit.artist,
          cover: cover,
          duration: hit.duration,
          found: cover != null,
          source: hit.source,
        );
      } catch (_) {
        // provider berikutnya
      }
    }
    return PosterTrack(query: q, title: q, artist: '');
  }

  Future<List<_Hit>> _itunes(String q) async {
    final uri = Uri.https('itunes.apple.com', '/search', {
      'term': q,
      'entity': 'song',
      'limit': '8',
      'country': 'ID',
    });
    final res = await httpClient.get(uri, headers: browserHeaders()).timeout(_timeout);
    if (res.statusCode != 200) return const [];
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    return [
      for (final item in (body['results'] as List? ?? const []))
        if (item is Map)
          _Hit(
            title: '${item['trackName'] ?? ''}',
            artist: '${item['artistName'] ?? ''}',
            duration: ((item['trackTimeMillis'] as num?)?.toDouble() ?? 0) ~/ 1000,
            covers: [
              if (item['artworkUrl100'] is String)
                '${item['artworkUrl100']}'.replaceAll(RegExp(r'\d+x\d+bb'), '600x600bb'),
            ],
            source: 'iTunes',
          ),
    ];
  }

  Future<List<_Hit>> _deezer(String q) async {
    final uri = Uri.https('api.deezer.com', '/search', {'q': q, 'limit': '8'});
    final res = await httpClient.get(uri, headers: browserHeaders()).timeout(_timeout);
    if (res.statusCode != 200) return const [];
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    return [
      for (final item in (body['data'] as List? ?? const []))
        if (item is Map)
          _Hit(
            title: '${item['title'] ?? ''}',
            artist: '${(item['artist'] as Map?)?['name'] ?? ''}',
            duration: ((item['duration'] as num?)?.toDouble() ?? 0).round(),
            covers: [
              for (final key in ['cover_big', 'cover_medium', 'album'])
                if (key == 'album')
                  if ((item['album'] as Map?)?['cover_big'] is String)
                    '${(item['album'] as Map)['cover_big']}'
                  else
                    ''
                else if (item[key] is String)
                  '${item[key]}',
            ].where((u) => u.isNotEmpty).toList(),
            source: 'Deezer',
          ),
    ];
  }

  Future<Uint8List?> _image(List<String> urls) async {
    for (final url in urls) {
      try {
        final res = await httpClient
            .get(Uri.parse(url), headers: browserHeaders())
            .timeout(_timeout);
        if (res.statusCode == 200 && res.bodyBytes.length > 1200) {
          return res.bodyBytes;
        }
      } catch (_) {
        // URL berikutnya
      }
    }
    return null;
  }

  /// Hasil dengan kata-kata query paling banyak muncul di judul + artis.
  _Hit? _best(String query, List<_Hit> hits) {
    _Hit? best;
    var bestScore = 0.45;
    for (final hit in hits) {
      final s = _score(query, hit.title, hit.artist);
      if (s > bestScore) {
        best = hit;
        bestScore = s;
      }
    }
    return best;
  }
}

const _bad = [
  'karaoke',
  'instrumental',
  'tribute',
  'made famous',
  'lullaby',
  'piano version',
  'slowed',
  'sped up',
  'nightcore',
];

String _norm(String s) => s
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
    .trim();

List<String> _tokens(String s) =>
    _norm(s).split(' ').where((t) => t.isNotEmpty).toList();

bool _same(String a, String b) {
  if (a == b) return true;
  if (a.length >= 3 && b.length >= 3 && (a.startsWith(b) || b.startsWith(a))) {
    return true;
  }
  return false;
}

double _score(String query, String title, String artist) {
  final q = _tokens(query);
  if (q.isEmpty) return 0;
  final pool = _tokens('$title $artist');
  final used = <int>{};
  var hit = 0;
  for (final token in q) {
    for (var i = 0; i < pool.length; i++) {
      if (used.contains(i)) continue;
      if (_same(token, pool[i])) {
        used.add(i);
        hit++;
        break;
      }
    }
  }
  var score = hit / q.length;
  final hay = '$title $artist'.toLowerCase();
  final queryLower = query.toLowerCase();
  if (_bad.any(hay.contains) && !_bad.any(queryLower.contains)) score -= 0.2;
  return score.clamp(0, 1).toDouble();
}
