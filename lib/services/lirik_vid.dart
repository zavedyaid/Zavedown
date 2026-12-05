import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../models/media.dart';
import '../models/search.dart';
import 'engine.dart';
import 'http_client.dart';
import 'search.dart';

/// Satu baris lirik dengan waktunya di lagu (detik, absolut dari awal audio).
class LirikLine {
  const LirikLine(this.t, this.text);

  final double t;
  final String text;

  /// Baris yang sudah digeser ke potongan yang dipilih (0 = awal potongan).
  LirikLine shifted(double start) => LirikLine(t - start, text);

  Map<String, dynamic> toJson() => {'t': t, 'text': text};

  @override
  String toString() => '${t.toStringAsFixed(2)} | $text';
}

/// Hasil pencarian lagu (judul YouTube + identitas video).
class LirikCandidate {
  const LirikCandidate({
    required this.videoId,
    required this.url,
    required this.title,
    this.author,
    this.thumb,
    this.duration,
  });

  final String videoId;
  final String url;
  final String title;
  final String? author;
  final String? thumb;
  final int? duration;

  String get durationLabel {
    final s = duration ?? 0;
    if (s <= 0) return '';
    final m = s ~/ 60;
    return '$m:${(s % 60).toString().padLeft(2, '0')}';
  }

  factory LirikCandidate.fromHit(SearchHit hit) {
    final id = YoutubeIds.of(hit.url) ?? '';
    return LirikCandidate(
      videoId: id,
      url: hit.url,
      title: hit.title,
      author: hit.author,
      thumb: hit.thumb,
      duration: hit.duration?.inSeconds,
    );
  }
}

/// Pola link YouTube yang dipakai studio lirik.
class YoutubeIds {
  static final _patterns = <RegExp>[
    RegExp(r'youtu\.be/([A-Za-z0-9_-]{11})'),
    RegExp(r'[?&]v=([A-Za-z0-9_-]{11})'),
    RegExp(r'/shorts/([A-Za-z0-9_-]{11})'),
    RegExp(r'/embed/([A-Za-z0-9_-]{11})'),
    RegExp(r'/live/([A-Za-z0-9_-]{11})'),
  ];

  static String? of(String url) {
    for (final re in _patterns) {
      final m = re.firstMatch(url);
      if (m != null) return m.group(1);
    }
    return null;
  }
}

/// Audio + lirik satu lagu, siap di-render.
///
/// Lirik diambil dari transcript YouTube video itu sendiri (caption otomatis
/// sudah bertimestamp, jadi tidak perlu menyamakan timing manual); kalau video
/// tidak punya caption, jatuh ke lrclib yang menyediakan lirik sinkron.
class LirikTrack {
  const LirikTrack({
    required this.videoUrl,
    required this.videoId,
    required this.title,
    required this.artist,
    required this.duration,
    required this.audioUrl,
    this.audioExt = 'm4a',
    this.audioHeaders,
    this.lines = const [],
    this.lyricSource = 'none',
    this.altLines = const [],
    this.altSource = 'none',
  });

  final String videoUrl;
  final String videoId;
  final String title;
  final String artist;
  final int duration;
  final String audioUrl;
  final String audioExt;
  final Map<String, String>? audioHeaders;
  final List<LirikLine> lines;

  /// `transcript` (caption YouTube), `lrclib` (lirik sinkron), atau `none`.
  final String lyricSource;

  /// Sumber lirik kedua (biasanya lrclib saat transcript dipakai) — supaya user
  /// bisa pilih teks yang lebih rapi tanpa kehilangan timing video.
  final List<LirikLine> altLines;
  final String altSource;

  bool get hasLyrics => lines.isNotEmpty;
  bool get hasAlt => altLines.isNotEmpty;
}

/// Sesi upload audio di server lirik.
class LirikSession {
  const LirikSession({
    required this.code,
    required this.name,
    required this.duration,
    this.maxSeconds = 90,
  });

  final String code;
  final String name;
  final double duration;
  final int maxSeconds;

  factory LirikSession.fromJson(Map<String, dynamic> json) => LirikSession(
        code: json['code']?.toString() ?? '',
        name: json['name']?.toString() ?? 'lagu',
        duration: (json['duration'] as num?)?.toDouble() ?? 0,
        maxSeconds: (json['maxSeconds'] as num?)?.toInt() ?? 90,
      );
}

/// Progres render dari `/lirikvid/api/status`.
class LirikJob {
  const LirikJob({
    this.state = 'queued',
    this.percent = 0,
    this.note = '',
    this.error,
    this.result,
  });

  final String state;
  final double percent;
  final String note;
  final String? error;
  final String? result;

  bool get busy => state == 'queued' || state == 'rendering';
  bool get done => state == 'done';

  factory LirikJob.fromJson(Map<String, dynamic> json) => LirikJob(
        state: json['state']?.toString() ?? 'queued',
        percent: (json['percent'] as num?)?.toDouble() ?? 0,
        note: json['note']?.toString() ?? '',
        error: json['error']?.toString(),
        result: json['result']?.toString(),
      );
}

/// Client studio lirik (`server/lirikvid.js` di zavedown.zavedya.id).
class LirikVid {
  LirikVid({
    this.base = '$kZavedownWeb/lirikvid',
    this.invidiousBase = kInvidiousBase,
    this.lrclibBase = 'https://lrclib.net',
    DownloadEngine? engine,
  }) : _engine = engine ?? DownloadEngine();

  final String base;
  final String invidiousBase;
  final String lrclibBase;
  final DownloadEngine _engine;

  /// Pilih track audio murni (M4A/WEBM/MP3), bukan video.
  static DownloadOption? _pickAudio(MediaResult result) {
    for (final d in result.downloads) {
      final q = (d.quality ?? '').toLowerCase();
      final f = (d.format ?? '').toLowerCase();
      if (q == 'audio' || f == 'm4a' || f == 'mp3' || f == 'webm' || f == 'opus') {
        return d;
      }
    }
    // Tidak ada track audio terpisah: file progresif (video+suara) tetap punya
    // audio, dan ffmpeg di server cuma butuh track suaranya.
    for (final d in result.downloads) {
      if (d.label.toLowerCase().contains('ada suara')) return d;
    }
    return result.downloads.isEmpty ? null : result.downloads.first;
  }

  static String _extOf(DownloadOption option) {
    final f = (option.format ?? '').toLowerCase();
    if (f.contains('mp3')) return 'mp3';
    if (f.contains('webm') || f.contains('opus')) return 'webm';
    return 'm4a';
  }

  // --------------------------------------------------------------- pencarian

  /// Cari lagu di YouTube (audio). Mengembalikan video yang bisa dipakai
  /// sebagai sumber audio + transcript.
  Future<List<LirikCandidate>> search(String query) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    final outcome = await const MediaSearch().searchDetailed(
      q,
      SearchKind.audio,
      platform: SearchPlatform.youtube,
    );
    return [
      for (final hit in outcome.hits)
        if (YoutubeIds.of(hit.url) != null) LirikCandidate.fromHit(hit),
    ];
  }

  // ------------------------------------------------------------------ siapkan

  /// Resolve audio + ambil lirik bertimestamp untuk satu video.
  Future<LirikTrack> prepare(String url) async {
    final id = YoutubeIds.of(url);
    if (id == null) {
      throw HttpError('Link YouTube tidak dikenali');
    }

    final result = await _engine.resolve(url);
    final audio = _pickAudio(result);
    if (audio == null) {
      throw HttpError('Audio lagu tidak ditemukan di video ini');
    }

    var transcriptLines = const <LirikLine>[];
    var lrclibLines = const <LirikLine>[];
    await Future.wait([
      () async {
        try {
          transcriptLines = await transcript(id);
        } catch (_) {
          // Transcript bisa dimatikan / instance Invidious sedang rewel.
        }
      }(),
      () async {
        try {
          lrclibLines = await lyricsFromLrclib(
            title: result.title,
            artist: result.author ?? '',
            duration: result.duration ?? 0,
          );
        } catch (_) {
          // lrclib cuma cadangan.
        }
      }(),
    ]);

    final lines = transcriptLines.isNotEmpty ? transcriptLines : lrclibLines;
    final source = transcriptLines.isNotEmpty
        ? 'transcript'
        : (lrclibLines.isNotEmpty ? 'lrclib' : 'none');

    final ext = _extOf(audio);
    return LirikTrack(
      videoUrl: url,
      videoId: id,
      title: result.title,
      artist: result.author ?? '',
      duration: result.duration ?? 0,
      audioUrl: audio.url,
      audioExt: ext,
      audioHeaders: audio.headers,
      lines: lines,
      lyricSource: source,
      altLines: transcriptLines.isNotEmpty ? lrclibLines : const [],
      altSource: transcriptLines.isNotEmpty && lrclibLines.isNotEmpty ? 'lrclib' : 'none',
    );
  }

  /// Transcript YouTube (caption otomatis) lewat instance Invidious — WebVTT
  /// yang sudah punya timestamp per baris.
  Future<List<LirikLine>> transcript(String videoId) async {
    final listRes = await getUrl(
      '$invidiousBase/api/v1/captions/$videoId',
      timeout: const Duration(seconds: 20),
    );
    if (listRes.statusCode != 200) return const [];
    final decoded = jsonDecode(utf8.decode(listRes.bodyBytes));
    final tracks = (decoded is Map ? decoded['captions'] : null) as List? ?? const [];
    if (tracks.isEmpty) return const [];

    Map? chosen;
    for (final raw in tracks.whereType<Map>()) {
      if (raw['languageCode'] == 'id') {
        chosen = raw;
        break;
      }
    }
    chosen ??= tracks.whereType<Map>().firstWhere(
          (m) => m['languageCode'] == 'en',
          orElse: () => tracks.whereType<Map>().first,
        );

    final path = chosen['url']?.toString();
    if (path == null || path.isEmpty) return const [];
    final uri = path.startsWith('http') ? path : '$invidiousBase$path';
    final res = await getUrl(uri, timeout: const Duration(seconds: 25));
    if (res.statusCode != 200) return const [];
    return parseWebVtt(utf8.decode(res.bodyBytes));
  }

  /// Cadangan: lrclib menyimpan lirik sinkron (LRC) untuk banyak lagu.
  Future<List<LirikLine>> lyricsFromLrclib({
    required String title,
    required String artist,
    required int duration,
  }) async {
    final queries = <String>[
      if (artist.trim().isNotEmpty) '$artist ${_cleanTitle(title)}',
      _cleanTitle(title),
    ];
    for (final q in queries) {
      final res = await getUrl(
        '$lrclibBase/api/search?q=${Uri.encodeQueryComponent(q)}',
        timeout: const Duration(seconds: 20),
      );
      if (res.statusCode != 200) continue;
      final decoded = jsonDecode(utf8.decode(res.bodyBytes));
      if (decoded is! List) continue;
      final records = decoded.whereType<Map>().toList();
      records.sort((a, b) => _distance(a, duration).compareTo(_distance(b, duration)));
      for (final rec in records) {
        final synced = rec['syncedLyrics']?.toString();
        if (synced == null || synced.trim().isEmpty) continue;
        final lines = parseLrc(synced);
        if (lines.isNotEmpty) return lines;
      }
    }
    return const [];
  }

  static double _distance(Map rec, int duration) {
    final d = (rec['duration'] as num?)?.toDouble() ?? 0;
    if (duration <= 0 || d <= 0) return 999;
    return (d - duration).abs();
  }

  /// Judul YouTube biasanya penuh embel-embel; buang yang mengganggu pencarian.
  static String _cleanTitle(String title) => title
      .replaceAll(RegExp(r'[\(\[].*?[\)\]]'), ' ')
      .replaceAll(RegExp(r'\b(official|video|lyrics?|lirik|audio|hd|mv|music)\b',
          caseSensitive: false), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  // ------------------------------------------------------------------- lirik

  /// Parse WebVTT dari caption YouTube.
  ///
  /// Caption otomatis bergulir: cue baru mengulang baris sebelumnya lalu
  /// menambah penggal berikutnya. Karena itu tiap baris yang sudah pernah
  /// muncul dibuang, dan yang tersisa adalah baris baru dengan waktu cue-nya.
  static List<LirikLine> parseWebVtt(String vtt) {
    final lines = <LirikLine>[];
    final seen = <String>{};
    final blocks = vtt.replaceAll('\r\n', '\n').split(RegExp(r'\n\s*\n'));
    for (final block in blocks) {
      final rows = block.split('\n');
      final arrow = rows.indexWhere((r) => r.contains('-->'));
      if (arrow < 0) continue;
      final stamp = _vttTime(rows[arrow].split('-->').first.trim());
      if (stamp == null) continue;
      for (final raw in rows.skip(arrow + 1)) {
        final text = _cleanCue(raw);
        if (text.isEmpty) continue;
        if (RegExp(r'^\[[^\]]*\]$').hasMatch(text)) continue;
        if (!RegExp(r'[A-Za-zÀ-ÿ0-9]').hasMatch(text)) continue;
        final key = text.toLowerCase();
        if (!seen.add(key)) continue;
        lines.add(LirikLine(stamp, text));
      }
    }
    lines.sort((a, b) => a.t.compareTo(b.t));
    return lines;
  }

  static double? _vttTime(String raw) {
    final parts = raw.split(':');
    if (parts.length < 2) return null;
    var seconds = 0.0;
    for (final part in parts) {
      seconds = seconds * 60 + (double.tryParse(part.replaceAll(',', '.')) ?? 0);
    }
    return seconds;
  }

  static String _cleanCue(String raw) => raw
      .replaceAll(RegExp(r'<[^>]*>'), '')
      .replaceAll('&amp;', '&')
      .replaceAll('&#39;', "'")
      .replaceAll('&quot;', '"')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  /// Parse lirik LRC (`[mm:ss.xx] teks`).
  static List<LirikLine> parseLrc(String lrc) {
    final out = <LirikLine>[];
    final re = RegExp(r'^\[(\d{1,3}):(\d{1,2}(?:[.,]\d{1,3})?)\]\s*(.*)$');
    for (final row in lrc.replaceAll('\r\n', '\n').split('\n')) {
      final m = re.firstMatch(row.trim());
      if (m == null) continue;
      final text = m.group(3)!.trim();
      if (text.isEmpty) continue;
      final t = int.parse(m.group(1)!) * 60 +
          double.parse(m.group(2)!.replaceAll(',', '.'));
      out.add(LirikLine(t, text));
    }
    out.sort((a, b) => a.t.compareTo(b.t));
    return out;
  }

  /// Baris lirik untuk potongan [start, start+length], sudah digeser ke 0.
  static List<LirikLine> window(List<LirikLine> lines, double start, int length) {
    final end = start + length;
    final out = <LirikLine>[];
    for (final line in lines) {
      if (line.t < start - 0.15 || line.t > end + 0.15) continue;
      out.add(line.shifted(start));
    }
    return out;
  }

  // ------------------------------------------------------------------ render

  /// Upload audio (streaming dari file, progres per byte) → kode sesi.
  Future<LirikSession> upload(
    File file, {
    void Function(double progress)? onProgress,
  }) async {
    final total = await file.length();
    if (total <= 0) throw HttpError('Audio kosong');
    final name = file.uri.pathSegments.isEmpty ? 'lagu.m4a' : file.uri.pathSegments.last;
    final uri = Uri.parse('$base/api/upload');
    final req = _FileUploadRequest('POST', uri, file, total, onProgress);
    req.headers['Content-Type'] = 'application/octet-stream';
    req.headers['X-File-Name'] = name;
    try {
      final res = await httpClient.send(req).timeout(const Duration(minutes: 3));
      final body = await res.stream.bytesToString();
      if (res.statusCode != 200) {
        throw HttpError(_errorOf(body) ?? 'Upload gagal (${res.statusCode})', res.statusCode);
      }
      return LirikSession.fromJson(jsonDecode(body) as Map<String, dynamic>);
    } on TimeoutException {
      throw HttpError('Upload ke server timeout — coba lagi.');
    }
  }

  Future<LirikJob> render({
    required String code,
    required double start,
    required int duration,
    required List<LirikLine> lines,
    String quality = 'cepat',
    String style = 'oled',
    String engine = 'kode2d',
    required String title,
    String artist = '',
  }) async {
    final json = await _json(
      '$base/api/render',
      body: jsonEncode({
        'code': code,
        'start': start,
        'duration': duration,
        'quality': quality,
        'style': style,
        'engine': engine,
        'title': title,
        'artist': artist,
        'author': 'ZaveDyaID',
        'lyrics': [for (final l in lines) l.toJson()],
      }),
    );
    return LirikJob.fromJson(json?['job'] as Map<String, dynamic>? ?? const {});
  }

  Future<LirikJob> status(String code) async {
    final json = await _json('$base/api/status?code=${Uri.encodeQueryComponent(code)}');
    return LirikJob.fromJson(json ?? const {});
  }

  String resultUrl(String code) => '$base/api/result?code=${Uri.encodeQueryComponent(code)}';

  Future<Map<String, dynamic>?> _json(String url, {String? body}) async {
    final uri = Uri.parse(url);
    final res = await (body == null
            ? httpClient.get(uri)
            : httpClient.post(uri,
                headers: {'Content-Type': 'application/json'}, body: body))
        .timeout(const Duration(seconds: 45));
    final text = utf8.decode(res.bodyBytes);
    if (res.statusCode != 200) {
      throw HttpError(_errorOf(text) ?? 'Server balas ${res.statusCode}', res.statusCode);
    }
    final decoded = jsonDecode(text);
    return decoded is Map<String, dynamic> ? decoded : null;
  }

  static String? _errorOf(String body) {
    try {
      final json = jsonDecode(body);
      if (json is Map && json['error'] != null) return json['error'].toString();
    } catch (_) {}
    return null;
  }
}

/// Request yang mengalirkan file dari disk dengan backpressure (progres = byte
/// yang benar-benar sudah dikirim, bukan yang sudah dijajarkan di memori).
class _FileUploadRequest extends http.BaseRequest {
  _FileUploadRequest(super.method, super.url, this.file, this.total, this.onProgress);

  final File file;
  final int total;
  final void Function(double progress)? onProgress;

  @override
  http.ByteStream finalize() {
    super.finalize();
    var sent = 0;
    return http.ByteStream(
      file.openRead().transform<List<int>>(
        StreamTransformer.fromHandlers(
          handleData: (chunk, sink) {
            sent += chunk.length;
            onProgress?.call(total <= 0 ? 0 : (sent / total).clamp(0.0, 1.0));
            sink.add(chunk);
          },
        ),
      ),
    );
  }
}
