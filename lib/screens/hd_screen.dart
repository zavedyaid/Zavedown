import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../core/theme.dart';
import '../core/ui.dart';
import '../services/hd_photo.dart';
import '../services/http_client.dart';
import '../services/status_hd.dart';
import '../services/storage.dart';
import '../services/video_picker.dart';

/// HD — naikin kualitas foto / video jadi lebih jernih.
///
/// FOTO: upscale 2× + pertajam, dikerjakan langsung di HP (tanpa upload).
/// VIDEO: di-upscale server ffmpeg ZaveDown sendiri (2×, lanczos + unsharp),
/// karena encoder video tidak ada di APK. Upload → render → simpan hasil.
class HdScreen extends StatefulWidget {
  const HdScreen({super.key});

  @override
  State<HdScreen> createState() => _HdScreenState();
}

class _HdScreenState extends State<HdScreen> {
  static const _hd = StatusHd();
  static const _maxBytes = 90 * 1024 * 1024;

  int _tab = 0;

  // ── foto ────────────────────────────────────────────────────────────────
  String? _photoPath;
  Uint8List? _photoBytes;
  HdPhoto? _photoOut;
  bool _photoBusy = false;
  String? _photoError;

  // ── video ───────────────────────────────────────────────────────────────
  File? _video;
  String _videoName = '';
  int _videoSize = 0;
  bool _uploading = false;
  double _uploadProgress = 0;
  bool _downloading = false;
  double _downloadProgress = 0;
  StatusHdSession? _session;
  StatusHdJob? _job;
  Timer? _timer;
  String? _videoError;
  String? _savedVideoPath;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  // ── foto ────────────────────────────────────────────────────────────────
  Future<void> _pickPhoto() async {
    setState(() {
      _photoError = null;
      _photoOut = null;
    });
    try {
      final picked = await const VideoPicker().pickImage();
      if (picked == null) return;
      final bytes = await File(picked.path).readAsBytes();
      if (!mounted) return;
      setState(() {
        _photoPath = picked.path;
        _photoBytes = bytes;
      });
    } catch (e) {
      if (mounted) setState(() => _photoError = e.toString());
    }
  }

  Future<void> _enhancePhoto() async {
    final path = _photoPath;
    if (path == null || _photoBusy) return;
    setState(() {
      _photoBusy = true;
      _photoError = null;
      _photoOut = null;
    });
    try {
      final out = await upscalePhoto(path);
      if (!mounted) return;
      setState(() => _photoOut = out);
    } catch (e) {
      if (mounted) setState(() => _photoError = e.toString());
    } finally {
      if (mounted) setState(() => _photoBusy = false);
    }
  }

  // ── video ───────────────────────────────────────────────────────────────
  Future<void> _pickVideo() async {
    setState(() {
      _videoError = null;
      _savedVideoPath = null;
      _job = null;
      _session = null;
    });
    try {
      final picked = await const VideoPicker().pick();
      if (picked == null) return;
      if (picked.size > _maxBytes) {
        setState(() => _videoError =
            'Video ${_fmt(picked.size)} — maksimal ${_fmt(_maxBytes)}.');
        return;
      }
      setState(() {
        _video = File(picked.path);
        _videoName = picked.name;
        _videoSize = picked.size;
      });
    } catch (e) {
      setState(() => _videoError = e.toString());
    }
  }

  Future<void> _enhanceVideo() async {
    final file = _video;
    if (file == null || _uploading) return;
    setState(() {
      _uploading = true;
      _uploadProgress = 0;
      _videoError = null;
      _savedVideoPath = null;
      _job = null;
    });
    try {
      final session = await _hd.upload(file, onProgress: (p) {
        if (mounted) setState(() => _uploadProgress = p);
      });
      if (!mounted) return;
      setState(() {
        _session = session;
        _uploading = false;
      });
      final job = await _hd.render(session.code, 'hd2x');
      if (!mounted) return;
      setState(() => _job = job);
      _poll();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _videoError = e.toString();
        _uploading = false;
      });
    }
  }

  void _poll() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 2), (timer) async {
      final session = _session;
      if (session == null) {
        timer.cancel();
        return;
      }
      try {
        final job = await _hd.status(session.code);
        if (!mounted) return;
        setState(() => _job = job);
        if (!job.isRunning) {
          timer.cancel();
          if (job.isDone) await _downloadResult(session.code, job);
        }
      } catch (e) {
        if (!mounted) return;
        setState(() => _videoError = e.toString());
        timer.cancel();
      }
    });
  }

  Future<void> _downloadResult(String code, StatusHdJob job) async {
    setState(() {
      _downloading = true;
      _downloadProgress = 0;
    });
    try {
      final url = job.result ?? _hd.resultUrl(code, quality: 'hd2x', download: true);
      final req = http.Request('GET', Uri.parse(url));
      final res = await httpClient.send(req).timeout(const Duration(seconds: 60));
      if (res.statusCode != 200) {
        throw HttpError('Gagal ambil hasil (${res.statusCode})', res.statusCode);
      }
      final total = res.contentLength ?? 0;
      final stamp = DateTime.now().millisecondsSinceEpoch;
      final file = await _target('hd-$stamp.mp4');
      final sink = file.openWrite();
      var received = 0;
      try {
        await for (final chunk in res.stream) {
          sink.add(chunk);
          received += chunk.length;
          if (total > 0 && mounted) {
            final p = (received / total).clamp(0.0, 1.0);
            // Batasi repaint: cukup tiap ~2%.
            if (p - _downloadProgress > 0.02 || p >= 1) {
              setState(() => _downloadProgress = p);
            }
          }
        }
        await sink.flush();
      } finally {
        await sink.close();
      }
      if (!mounted) return;
      setState(() => _savedVideoPath = file.path);
      zavToast(context, 'Hasil HD disimpan: ${file.path}');
    } catch (e) {
      if (mounted) setState(() => _videoError = e.toString());
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  // ── util ────────────────────────────────────────────────────────────────
  Future<File> _target(String name) async {
    final public = await PublicStorage.downloadsDir();
    if (public != null) return File('${public.path}/$name');
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory('${docs.path}/ZaveDown');
    if (!await dir.exists()) await dir.create(recursive: true);
    return File('${dir.path}/$name');
  }

  Future<void> _savePhoto() async {
    final out = _photoOut;
    if (out == null) return;
    try {
      final stamp = DateTime.now().millisecondsSinceEpoch;
      final file = await _target('hd-$stamp.jpg');
      await file.writeAsBytes(out.bytes, flush: true);
      if (!mounted) return;
      zavToast(context, 'Foto HD disimpan: ${file.path}');
    } catch (e) {
      if (mounted) setState(() => _photoError = e.toString());
    }
  }

  Future<void> _sharePhoto() async {
    final out = _photoOut;
    if (out == null) return;
    try {
      final stamp = DateTime.now().millisecondsSinceEpoch;
      final tmp = await getTemporaryDirectory();
      final file = File('${tmp.path}/hd-$stamp.jpg');
      await file.writeAsBytes(out.bytes, flush: true);
      await Share.shareXFiles([XFile(file.path)]);
    } catch (e) {
      if (mounted) setState(() => _photoError = e.toString());
    }
  }

  Future<void> _shareVideo() async {
    final path = _savedVideoPath;
    if (path == null) return;
    try {
      await Share.shareXFiles([XFile(path)]);
    } catch (e) {
      if (mounted) setState(() => _videoError = e.toString());
    }
  }

  static String _fmt(int bytes) {
    if (bytes >= 1048576) return '${(bytes / 1048576).toStringAsFixed(1)} MB';
    return '${(bytes / 1024).toStringAsFixed(0)} KB';
  }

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
                title: 'HD',
                actions: [
                  IconSquare(
                    icon: Icons.close,
                    onTap: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: NeoButton(
                        label: 'Foto',
                        small: true,
                        filled: _tab == 0,
                        expand: true,
                        onTap: () => setState(() => _tab = 0),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: NeoButton(
                        label: 'Video',
                        small: true,
                        filled: _tab == 1,
                        expand: true,
                        onTap: () => setState(() => _tab = 1),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
                  children: [
                    if (_tab == 0) ..._photoTab(line, sub) else ..._videoTab(line, sub),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _photoTab(Color line, Color sub) {
    final bytes = _photoOut?.bytes ?? _photoBytes;
    final out = _photoOut;
    return [
      NeoCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('HD FOTO · 2×',
                style: TextStyle(
                    fontFamily: 'Anton',
                    fontSize: 15,
                    letterSpacing: 0.5,
                    color: line)),
            const SizedBox(height: 6),
            Text(
              'Foto di-upscale 2× (maks 2560 px), dipertajam, kontras & '
              'saturasi dinaikin. Semua di HP — tidak diupload ke server.',
              style: TextStyle(
                  fontFamily: 'DMMono', fontSize: 10.5, height: 1.55, color: sub),
            ),
            const SizedBox(height: 12),
            if (bytes != null)
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 300),
                  child: Image.memory(bytes, fit: BoxFit.contain, gaplessPlayback: true),
                ),
              ),
            if (out != null) ...[
              const SizedBox(height: 8),
              Text(
                '${out.label} · ${_fmt(out.bytes.length)}',
                style: TextStyle(
                    fontFamily: 'DMMono', fontSize: 10, color: sub),
              ),
            ],
            const SizedBox(height: 12),
            NeoButton(
              label: _photoPath == null ? 'Pilih foto' : 'Ganti foto',
              icon: Icons.image_outlined,
              small: _photoPath != null,
              expand: true,
              onTap: _pickPhoto,
            ),
            const SizedBox(height: 8),
            NeoButton(
              label: _photoBusy ? 'Memproses…' : 'Jadikan HD',
              icon: Icons.hd_outlined,
              filled: true,
              expand: true,
              busy: _photoBusy,
              onTap: _photoPath == null || _photoBusy ? null : _enhancePhoto,
            ),
            if (out != null) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: NeoButton(
                      label: 'Simpan',
                      icon: Icons.download,
                      small: true,
                      expand: true,
                      onTap: _savePhoto,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: NeoButton(
                      label: 'Share',
                      icon: Icons.share,
                      small: true,
                      filled: true,
                      expand: true,
                      onTap: _sharePhoto,
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
      if (_photoError != null) ...[
        const SizedBox(height: 12),
        Text(_photoError!,
            style: const TextStyle(
                fontFamily: 'DMMono',
                fontSize: 10,
                height: 1.5,
                color: ZavColors.accent)),
      ],
    ];
  }

  List<Widget> _videoTab(Color line, Color sub) {
    final job = _job;
    final saved = _savedVideoPath;
    return [
      NeoCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('HD VIDEO · 2×',
                style: TextStyle(
                    fontFamily: 'Anton',
                    fontSize: 15,
                    letterSpacing: 0.5,
                    color: line)),
            const SizedBox(height: 6),
            Text(
              'Video di-upscale 2× (lanczos + unsharp) di server render '
              'ZaveDown, frame rate & rasio tetap. Maks ${_fmt(_maxBytes)}.',
              style: TextStyle(
                  fontFamily: 'DMMono', fontSize: 10.5, height: 1.55, color: sub),
            ),
            const SizedBox(height: 12),
            if (_video != null)
              Text(
                '${_videoName.isEmpty ? 'video' : _videoName} · ${_fmt(_videoSize)}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontFamily: 'DMMono', fontSize: 10.5, color: line),
              ),
            const SizedBox(height: 10),
            NeoButton(
              label: _video == null ? 'Pilih video' : 'Ganti video',
              icon: Icons.video_library_outlined,
              small: _video != null,
              expand: true,
              onTap: _uploading ? null : _pickVideo,
            ),
            const SizedBox(height: 8),
            NeoButton(
              label: _downloading
                  ? 'Ambil hasil ${(_downloadProgress * 100).round()}%'
                  : (_uploading
                      ? 'Upload ${(_uploadProgress * 100).round()}%'
                      : (job != null && job.isRunning
                          ? 'Render ${job.percent}%'
                          : 'Jadikan HD')),
              icon: Icons.hd_outlined,
              filled: true,
              expand: true,
              busy: _uploading || _downloading,
              onTap: _video == null ||
                      _uploading ||
                      (job != null && job.isRunning)
                  ? null
                  : _enhanceVideo,
            ),
            if (job != null && job.isRunning) ...[
              const SizedBox(height: 10),
              ClipRRect(
                child: LinearProgressIndicator(
                  value: job.percent / 100,
                  minHeight: 12,
                  backgroundColor: ZavColors.muted.withValues(alpha: 0.2),
                  color: ZavColors.accent,
                ),
              ),
            ],
            if (job != null && job.isError) ...[
              const SizedBox(height: 10),
              Text('Render gagal: ${job.error ?? 'error'}',
                  style: const TextStyle(
                      fontFamily: 'DMMono',
                      fontSize: 10,
                      height: 1.5,
                      color: ZavColors.accent)),
            ],
            if (saved != null) ...[
              const SizedBox(height: 10),
              Text(
                'Tersimpan: $saved',
                style: TextStyle(
                    fontFamily: 'DMMono', fontSize: 9.5, height: 1.5, color: sub),
              ),
              const SizedBox(height: 8),
              NeoButton(
                label: 'Share hasil',
                icon: Icons.share,
                small: true,
                expand: true,
                onTap: _shareVideo,
              ),
            ],
          ],
        ),
      ),
      if (_videoError != null) ...[
        const SizedBox(height: 12),
        Text(_videoError!,
            style: const TextStyle(
                fontFamily: 'DMMono',
                fontSize: 10,
                height: 1.5,
                color: ZavColors.accent)),
      ],
    ];
  }
}
