import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';

import '../core/anim.dart';
import '../core/theme.dart';
import '../core/ui.dart';
import '../services/http_client.dart';
import '../services/lirik_vid.dart';
import '../services/storage.dart';

/// Studio Lirik — cari lagu, ambil liriknya dari transcript YouTube (sudah
/// bertimestamp), pilih potongan, lalu render MP4 lirik di server mirror.
///
/// Tidak ada upload manual: audio lagu diunduh langsung dari stream YouTube,
/// dikirim ke server sekali per lagu, dan render berikutnya memakai sesi yang
/// sama.
class LirikVidScreen extends StatefulWidget {
  const LirikVidScreen({super.key});

  @override
  State<LirikVidScreen> createState() => _LirikVidScreenState();
}

class _LirikVidScreenState extends State<LirikVidScreen> {
  final _vid = LirikVid();
  final _query = TextEditingController();

  List<LirikCandidate> _results = const [];
  bool _searching = false;

  LirikTrack? _track;
  LirikSession? _session;
  File? _audio;

  double _start = 0;
  int _length = 15;
  String _style = 'oled';
  String _quality = 'cepat';
  bool _threeD = false;
  bool _useAlt = false;

  bool _busy = false;
  String _busyLabel = '';
  double _progress = 0;
  String? _error;

  LirikJob? _job;
  Timer? _poll;
  String? _resultUrl;
  VideoPlayerController? _vc;
  String? _savedPath;
  bool _saving = false;

  static const _lengths = [10, 15, 20, 30, 45, 60, 90];
  static const _styles = {
    'oled': 'OLED',
    'crisp': 'CRISP',
    'bold': 'BOLD',
    'rose': 'ROSE',
  };

  @override
  void dispose() {
    _poll?.cancel();
    _vc?.dispose();
    _query.dispose();
    super.dispose();
  }

  // ── pencarian ────────────────────────────────────────────────────────────

  Future<void> _search() async {
    final q = _query.text.trim();
    if (q.isEmpty) return;
    setState(() {
      _searching = true;
      _error = null;
      _results = const [];
    });

    // Link YouTube ditempel langsung: tidak perlu cari, langsung siapkan.
    if (YoutubeIds.of(q) != null) {
      setState(() => _searching = false);
      await _prepare(q, title: 'YouTube');
      return;
    }

    try {
      final hits = await _vid.search(q);
      if (!mounted) return;
      setState(() {
        _results = hits;
        _searching = false;
        if (hits.isEmpty) _error = 'Lagu tidak ketemu — coba kata kunci lain';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _searching = false;
        _error = e.toString();
      });
    }
  }

  Future<void> _prepare(String url, {String title = ''}) async {
    _poll?.cancel();
    await _vc?.pause();
    setState(() {
      _busy = true;
      _busyLabel = 'Mengambil audio & lirik…';
      _progress = 0;
      _error = null;
      _track = null;
      _session = null;
      _audio = null;
      _job = null;
      _resultUrl = null;
      _savedPath = null;
      _results = const [];
    });
    await _vc?.dispose();
    _vc = null;

    try {
      final track = await _vid.prepare(url);
      if (!mounted) return;
      setState(() {
        _track = track;
        _start = 0;
        _useAlt = false;
        _length = _defaultLength(track);
        _busy = false;
        if (!track.hasLyrics) {
          _error = 'Video ini tidak punya transcript/lirik bertimestamp. '
              'Coba video lirik lain.';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'Gagal: $e';
      });
    }
  }

  int _defaultLength(LirikTrack track) {
    final dur = track.duration;
    if (dur <= 0) return 15;
    return dur < 20 ? (dur < 10 ? dur : 10) : 15;
  }

  /// Lirik yang sedang dipakai (transcript YouTube atau lrclib).
  List<LirikLine> get _activeLines {
    final track = _track;
    if (track == null) return const [];
    if (_useAlt && track.altLines.isNotEmpty) return track.altLines;
    return track.lines;
  }

  // ── render ───────────────────────────────────────────────────────────────

  double get _maxStart {
    final dur = _track?.duration ?? 0;
    if (dur <= 0) return 0;
    return (dur - _length).clamp(0, dur).toDouble();
  }

  Future<void> _render() async {
    final track = _track;
    if (track == null) return;
    final lines = LirikVid.window(_activeLines, _start, _length);
    if (lines.isEmpty) {
      setState(() => _error = 'Tidak ada baris lirik di potongan ini — geser waktunya');
      return;
    }

    setState(() {
      _busy = true;
      _busyLabel = 'Menyiapkan audio…';
      _progress = 0;
      _error = null;
      _job = null;
      _resultUrl = null;
      _savedPath = null;
    });

    try {
      final audio = await _ensureAudio(track);
      if (!mounted) return;
      setState(() => _busyLabel = 'Mengirim audio ke server…');
      var session = _session;
      if (session == null) {
        session = await _vid.upload(
          audio,
          onProgress: (p) => setState(() => _progress = 0.05 + p * 0.45),
        );
        _session = session;
      }
      if (!mounted) return;

      // Durasi nyata dari server lebih akurat daripada metadata YouTube.
      final realDur = session.duration;
      if (realDur > 0 && _start + _length > realDur + 0.5) {
        final fixed = (_start + _length - realDur).clamp(0, _start).toDouble();
        _start = fixed;
        if (_length > realDur) _length = realDur.floor();
      }

      setState(() {
        _busyLabel = 'Render ${_length}s…';
        _progress = 0.5;
      });
      final job = await _vid.render(
        code: session.code,
        start: _start,
        duration: _length,
        lines: LirikVid.window(_activeLines, _start, _length),
        quality: _quality,
        style: _style,
        engine: _threeD ? 'vscode3d' : 'kode2d',
        title: track.title,
        artist: track.artist,
      );
      if (!mounted) return;
      setState(() => _job = job);
      _startPoll(session.code);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _progress = 0;
        _error = 'Render gagal: $e';
      });
    }
  }

  /// Unduh audio dari stream YouTube ke file temp, sekali per video.
  Future<File> _ensureAudio(LirikTrack track) async {
    final cached = _audio;
    if (cached != null && cached.existsSync() && cached.lengthSync() > 20000) {
      return cached;
    }
    final tmp = await getTemporaryDirectory();
    final file = File('${tmp.path}/lirik-${track.videoId}.${track.audioExt}');
    if (file.existsSync() && file.lengthSync() > 20000) {
      _audio = file;
      return file;
    }

    setState(() => _busyLabel = 'Mengunduh audio lagu…');
    Future<http.StreamedResponse> open(String target) {
      final req = http.Request('GET', Uri.parse(target));
      req.headers
        ..addAll(browserHeaders(extra: {'Accept': '*/*'}))
        ..addAll(track.audioHeaders ?? const {});
      return httpClient.send(req).timeout(const Duration(seconds: 45));
    }

    var res = await open(track.audioUrl);
    if (res.statusCode != 200 && res.statusCode != 206) {
      // googlevideo kadang menolak koneksi langsung; mirror mem-proxy sekali.
      res = await open('$kZavedownWeb/stream?url=${Uri.encodeComponent(track.audioUrl)}');
    }
    if (res.statusCode != 200 && res.statusCode != 206) {
      throw HttpError('Audio YouTube balas ${res.statusCode}', res.statusCode);
    }
    final total = res.contentLength ?? 0;
    final sink = file.openWrite();
    var received = 0;
    try {
      await for (final chunk in res.stream.timeout(const Duration(seconds: 60))) {
        sink.add(chunk);
        received += chunk.length;
        if (!mounted) continue;
        if (total > 0) {
          final p = (received / total).clamp(0.0, 1.0) * 0.05;
          if (p - _progress > 0.005) setState(() => _progress = p);
        }
      }
      await sink.flush();
    } finally {
      await sink.close();
    }
    if (received <= 0) throw HttpError('Audio kosong');
    _audio = file;
    return file;
  }

  void _startPoll(String code) {
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(milliseconds: 1300), (_) async {
      try {
        final job = await _vid.status(code);
        if (!mounted) return;
        setState(() {
          _job = job;
          if (job.busy) {
            _progress = 0.5 + job.percent.clamp(0, 100) / 200;
            _busyLabel = job.note.isEmpty ? 'Render…' : job.note;
          }
        });
        if (job.done) {
          _poll?.cancel();
          final rel = job.result;
          final url = rel == null || rel.isEmpty
              ? _vid.resultUrl(code)
              : (rel.startsWith('http') ? rel : '$kZavedownWeb$rel');
          await _openResult(url);
        } else if (job.state == 'error') {
          _poll?.cancel();
          setState(() {
            _busy = false;
            _error = job.error ?? 'Render gagal';
          });
        }
      } catch (_) {
        // Server sesekali 502 saat nginx reload — poll lagi, jangan matikan.
      }
    });
  }

  Future<void> _openResult(String url) async {
    await _vc?.dispose();
    final vc = VideoPlayerController.networkUrl(Uri.parse(url));
    try {
      await vc.initialize();
      await vc.setLooping(true);
      await vc.play();
      if (!mounted) {
        await vc.dispose();
        return;
      }
      setState(() {
        _vc = vc;
        _resultUrl = url;
        _busy = false;
        _progress = 1;
      });
    } catch (e) {
      await vc.dispose();
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'Hasil render tidak bisa diputar: $e';
      });
    }
  }

  Future<void> _save() async {
    final url = _resultUrl;
    if (url == null || _saving) return;
    setState(() => _saving = true);
    try {
      final dir = await PublicStorage.downloadsDir();
      final target = dir ?? await getApplicationDocumentsDirectory();
      final stamp = DateTime.now().millisecondsSinceEpoch;
      final file = File('${target.path}/lirik-$stamp.mp4');
      final res = await httpClient
          .send(http.Request('GET', Uri.parse(url)))
          .timeout(const Duration(seconds: 45));
      if (res.statusCode != 200) {
        throw HttpError('Unduh hasil gagal (${res.statusCode})', res.statusCode);
      }
      final sink = file.openWrite();
      try {
        await for (final chunk in res.stream.timeout(const Duration(seconds: 60))) {
          sink.add(chunk);
        }
        await sink.flush();
      } finally {
        await sink.close();
      }
      if (!mounted) return;
      setState(() {
        _savedPath = file.path;
        _saving = false;
      });
      zavToast(context, 'Video disimpan: ${file.path}');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'Simpan gagal: $e';
      });
    }
  }

  Future<void> _share() async {
    final path = _savedPath;
    if (path == null) return;
    try {
      await Share.shareXFiles([XFile(path)]);
    } catch (e) {
      if (mounted) zavToast(context, 'Bagikan gagal: $e');
    }
  }

  // ── UI ───────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final line = dark ? ZavColors.darkInk : ZavColors.ink;
    final sub = dark ? const Color(0xFFB4B4B8) : ZavColors.mutedFg;

    return Scaffold(
      body: DotBackground(
        child: SafeArea(
          child: Column(
            children: [
              NeoHeader(
                title: 'LIRIK VID',
                actions: [
                  IconSquare(
                    icon: Icons.close,
                    onTap: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
                  children: [
                    _searchCard(line, sub),
                    if (_busy) ...[
                      const SizedBox(height: 14),
                      _busyCard(line),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      _errorCard(line),
                    ],
                    if (_results.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      Text('HASIL PENCARIAN',
                          style: TextStyle(
                              fontFamily: 'Anton',
                              fontSize: 15,
                              letterSpacing: 0.5,
                              color: line)),
                      const SizedBox(height: 10),
                      for (final hit in _results) ...[
                        _resultRow(hit, line, sub),
                        const SizedBox(height: 8),
                      ],
                    ],
                    if (_track != null) ...[
                      const SizedBox(height: 16),
                      _songCard(line, sub),
                      const SizedBox(height: 16),
                      _segmentCard(line, sub),
                      const SizedBox(height: 16),
                      _renderCard(line, sub),
                    ],
                    if (_resultUrl != null) ...[
                      const SizedBox(height: 16),
                      _previewCard(line, sub),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _searchCard(Color line, Color sub) {
    return NeoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('CARI LAGU',
              style: TextStyle(
                  fontFamily: 'Anton',
                  fontSize: 15,
                  letterSpacing: 0.5,
                  color: line)),
          const SizedBox(height: 8),
          TextField(
            controller: _query,
            textInputAction: TextInputAction.search,
            style: const TextStyle(fontFamily: 'DMMono', fontSize: 13),
            onSubmitted: (_) => _search(),
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: 'Judul lagu, atau tempel link YouTube',
              suffixIcon: _query.text.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.close, size: 16),
                      onPressed: () {
                        _query.clear();
                        setState(() {});
                      },
                    ),
            ),
          ),
          const SizedBox(height: 10),
          NeoButton(
            label: _searching ? 'MENCARI…' : 'CARI & AMBIL LIRIK',
            icon: Icons.search,
            filled: true,
            expand: true,
            busy: _searching,
            onTap: _searching ? null : _search,
          ),
          const SizedBox(height: 6),
          Text(
            'Audio + lirik diambil otomatis dari YouTube (transcript), '
            'jadi tidak ada upload file.',
            style: TextStyle(fontFamily: 'DMMono', fontSize: 10, height: 1.5, color: sub),
          ),
        ],
      ),
    );
  }

  Widget _busyCard(Color line) {
    return NeoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_busyLabel.isEmpty ? 'MEMPROSES…' : _busyLabel.toUpperCase(),
              style: TextStyle(
                  fontFamily: 'Anton',
                  fontSize: 14,
                  letterSpacing: 0.4,
                  color: line)),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: LinearProgressIndicator(
              value: _progress <= 0 ? null : _progress.clamp(0.0, 1.0),
              minHeight: 8,
              color: ZavColors.accent,
              backgroundColor: ZavColors.accent.withValues(alpha: 0.15),
            ),
          ),
          const SizedBox(height: 6),
          Text('${(_progress * 100).round()}%',
              style: const TextStyle(fontFamily: 'DMMono', fontSize: 10)),
        ],
      ),
    );
  }

  Widget _errorCard(Color line) {
    return NeoCard(
      color: ZavColors.accent,
      borderColor: ZavColors.ink,
      child: Text(_error!,
          style: const TextStyle(
              fontFamily: 'DMMono', fontSize: 11.5, height: 1.5, color: Colors.white)),
    );
  }

  Widget _resultRow(LirikCandidate hit, Color line, Color sub) {
    return NeoCard(
      padding: const EdgeInsets.all(9),
      offset: ZavTheme.shadowBtn,
      onTap: () => _prepare(hit.url, title: hit.title),
      child: Row(
        children: [
          Container(
            width: 52,
            height: 39,
            color: ZavColors.muted,
            child: hit.thumb == null
                ? const Icon(Icons.music_note, size: 16)
                : Image.network(
                    hit.thumb!,
                    fit: BoxFit.cover,
                    headers: imageHeaders(),
                    errorBuilder: (_, _, _) => const Icon(Icons.music_note, size: 16),
                  ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(hit.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontFamily: 'DMMono',
                        fontSize: 11.5,
                        height: 1.35,
                        fontWeight: FontWeight.w600,
                        color: line)),
                const SizedBox(height: 2),
                Text(
                  [if ((hit.author ?? '').isNotEmpty) hit.author!, hit.durationLabel]
                      .where((s) => s.isNotEmpty)
                      .join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontFamily: 'DMMono', fontSize: 9.5, color: sub),
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right, size: 18),
        ],
      ),
    );
  }

  Widget _songCard(Color line, Color sub) {
    final track = _track!;
    final source = _useAlt && track.hasAlt ? track.altSource : track.lyricSource;
    final sourceLabel = switch (source) {
      'transcript' => 'TRANSCRIPT YOUTUBE',
      'lrclib' => 'LIRIK SINKRON (LRCLIB)',
      _ => 'TANPA LIRIK',
    };
    return NeoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(track.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontFamily: 'Anton',
                        fontSize: 16,
                        letterSpacing: 0.3,
                        color: line)),
              ),
              const SizedBox(width: 8),
              NeoTag(label: sourceLabel, color: ZavColors.accent, textColor: Colors.white),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            [
              if (track.artist.isNotEmpty) track.artist,
              '${_activeLines.length} baris lirik',
              if (track.duration > 0) _clock(track.duration),
            ].join(' · '),
            style: TextStyle(fontFamily: 'DMMono', fontSize: 10, color: sub),
          ),
          if (track.hasAlt) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              children: [
                _chip('Transcript video', !_useAlt, () => setState(() => _useAlt = false)),
                _chip('Lirik lrclib', _useAlt, () => setState(() => _useAlt = true)),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _segmentCard(Color line, Color sub) {
    final track = _track!;
    final maxStart = _maxStart;
    final lines = LirikVid.window(_activeLines, _start, _length);
    return NeoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('POTONGAN',
              style: TextStyle(
                  fontFamily: 'Anton',
                  fontSize: 15,
                  letterSpacing: 0.5,
                  color: line)),
          const SizedBox(height: 6),
          Text(
            'Mulai ${_clock(_start.toInt())} · durasi ${_length}s · '
            '${lines.length} baris lirik',
            style: TextStyle(fontFamily: 'DMMono', fontSize: 10.5, color: sub),
          ),
          if (track.duration > 0) ...[
            const SizedBox(height: 2),
            Slider(
              value: _start.clamp(0, maxStart == 0 ? 0.0 : maxStart),
              max: maxStart == 0 ? 1 : maxStart,
              divisions: (maxStart * 2).round() < 1 ? null : (maxStart * 2).round(),
              label: _clock(_start.toInt()),
              activeColor: ZavColors.accent,
              onChanged: maxStart == 0
                  ? null
                  : (v) => setState(() => _start = (v * 2).round() / 2),
            ),
          ],
          Text('DURASI',
              style: TextStyle(fontFamily: 'DMMono', fontSize: 9, letterSpacing: 0.6, color: sub)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final len in _lengths)
                _chip('$len s', _length == len && !_threeD, () {
                  setState(() {
                    _threeD = false;
                    _length = len;
                    _start = _start.clamp(0, _maxStart).toDouble();
                  });
                }),
              _chip('3D 20s', _threeD, () {
                setState(() {
                  _threeD = true;
                  _length = _length > 20 ? 20 : _length;
                  _start = _start.clamp(0, _maxStart).toDouble();
                });
              }),
            ],
          ),
          const SizedBox(height: 10),
          Text('GAYA',
              style: TextStyle(fontFamily: 'DMMono', fontSize: 9, letterSpacing: 0.6, color: sub)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final entry in _styles.entries)
                _chip(entry.value, _style == entry.key,
                    () => setState(() => _style = entry.key)),
            ],
          ),
          const SizedBox(height: 10),
          Text('KUALITAS',
              style: TextStyle(fontFamily: 'DMMono', fontSize: 9, letterSpacing: 0.6, color: sub)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            children: [
              _chip('720 × 1280', _quality == 'cepat',
                  () => setState(() => _quality = 'cepat')),
              _chip('1080 × 1920', _quality == 'hd',
                  () => setState(() => _quality = 'hd')),
            ],
          ),
          if (lines.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(9),
              color: ZavColors.muted,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final l in lines.take(5))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: Text(
                        '${l.t.clamp(0, 999).toStringAsFixed(1)}s  ${l.text}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontFamily: 'DMMono', fontSize: 10),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _chip(String label, bool on, VoidCallback onTap) {
    return GestureDetector(
      onTap: _busy ? null : onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: on ? ZavColors.accent : Colors.transparent,
          border: Border.all(
              color: on ? ZavColors.accent : ZavColors.mutedFg, width: 1.5),
        ),
        child: Text(
          label.toUpperCase(),
          style: TextStyle(
            fontFamily: 'DMMono',
            fontSize: 10,
            letterSpacing: 0.4,
            fontWeight: FontWeight.w700,
            color: on ? Colors.white : ZavColors.mutedFg,
          ),
        ),
      ),
    );
  }

  Widget _renderCard(Color line, Color sub) {
    final job = _job;
    final canRender = !_busy && _activeLines.isNotEmpty;
    return NeoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('RENDER',
              style: TextStyle(
                  fontFamily: 'Anton',
                  fontSize: 15,
                  letterSpacing: 0.5,
                  color: line)),
          const SizedBox(height: 6),
          Text(
            job == null
                ? 'Video 9:16, teks diketik gaya editor kode. '
                    'Render jalan di server, HP cuma muter hasilnya.'
                : 'Status: ${job.state} · ${job.percent.toStringAsFixed(0)}%',
            style: TextStyle(fontFamily: 'DMMono', fontSize: 10, height: 1.5, color: sub),
          ),
          const SizedBox(height: 10),
          NeoButton(
            label: job?.busy == true ? 'RENDER…' : 'RENDER VIDEO LIRIK',
            icon: Icons.movie_creation_outlined,
            filled: true,
            expand: true,
            busy: _busy,
            onTap: canRender ? _render : null,
          ),
        ],
      ),
    );
  }

  Widget _previewCard(Color line, Color sub) {
    final vc = _vc;
    return NeoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('HASIL',
              style: TextStyle(
                  fontFamily: 'Anton',
                  fontSize: 15,
                  letterSpacing: 0.5,
                  color: line)),
          const SizedBox(height: 10),
          if (vc != null && vc.value.isInitialized)
            Center(
              child: AspectRatio(
                aspectRatio: vc.value.aspectRatio == 0 ? 9 / 16 : vc.value.aspectRatio,
                child: Stack(
                  alignment: Alignment.bottomCenter,
                  children: [
                    VideoPlayer(vc),
                    GestureDetector(
                      onTap: () => setState(() {
                        vc.value.isPlaying ? vc.pause() : vc.play();
                      }),
                      child: Container(
                        color: Colors.black12,
                        padding: const EdgeInsets.all(6),
                        child: Icon(
                          vc.value.isPlaying ? Icons.pause : Icons.play_arrow,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            Center(child: ZavLoader(label: 'MEMUAT HASIL…')),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: NeoButton(
                  label: _saving ? 'MENYIMPAN…' : 'SIMPAN',
                  icon: Icons.download,
                  filled: true,
                  busy: _saving,
                  expand: true,
                  onTap: _saving ? null : _save,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: NeoButton(
                  label: 'BAGIKAN',
                  icon: Icons.share,
                  expand: true,
                  onTap: _savedPath == null ? null : _share,
                ),
              ),
            ],
          ),
          if (_savedPath != null) ...[
            const SizedBox(height: 6),
            Text(_savedPath!,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontFamily: 'DMMono', fontSize: 9, color: sub)),
          ],
        ],
      ),
    );
  }

  static String _clock(int seconds) {
    final s = seconds < 0 ? 0 : seconds;
    final m = s ~/ 60;
    return '$m:${(s % 60).toString().padLeft(2, '0')}';
  }
}
