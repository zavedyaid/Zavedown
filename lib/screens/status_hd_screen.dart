import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';

import '../core/theme.dart';
import '../core/ui.dart';
import '../services/http_client.dart';
import '../services/status_hd.dart';
import '../services/video_picker.dart';

/// Status HD — upload the video here, pick 1080p/720p 60fps, and the WhatsApp
/// bot sends the finished file back to the chat.
///
/// The render itself runs on ZaveDown's own web server
/// (zavedown.zavedya.id/statushd, ffmpeg); this screen is the upload + quality
/// picker + progress, plus the anti-compression checklist that decides whether
/// the status still looks HD after WhatsApp. The bot sends the finished file.
class StatusHdScreen extends StatefulWidget {
  const StatusHdScreen({super.key});

  @override
  State<StatusHdScreen> createState() => _StatusHdScreenState();
}

class _StatusHdScreenState extends State<StatusHdScreen> {
  static const _hd = StatusHd();
  // Cloudflare menolak body > 100 MB, jadi batas upload dijaga di bawahnya.
  static const _maxBytes = 90 * 1024 * 1024;

  File? _file;
  String _fileName = '';
  int _fileSize = 0;

  bool _uploading = false;
  double _uploadProgress = 0;

  StatusHdSession? _session;
  StatusHdJob? _job;
  Timer? _timer;
  String? _error;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _pick() async {
    setState(() => _error = null);
    try {
      final picked = await const VideoPicker().pick();
      if (picked == null) return;
      final file = File(picked.path);
      if (picked.size > _maxBytes) {
        setState(() => _error =
            'Video ${_fmt(picked.size)} — maksimal ${_fmt(_maxBytes)}. Potong dulu.');
        return;
      }
      setState(() {
        _file = file;
        _fileName = picked.name;
        _fileSize = picked.size;
        _session = null;
        _job = null;
      });
    } catch (e) {
      setState(() => _error = e.toString());
    }
  }

  Future<void> _upload() async {
    final file = _file;
    if (file == null || _uploading) return;
    setState(() {
      _uploading = true;
      _uploadProgress = 0;
      _error = null;
    });
    try {
      final session = await _hd.upload(
        file,
        onProgress: (p) {
          if (mounted) setState(() => _uploadProgress = p.clamp(0, 1));
        },
      );
      if (!mounted) return;
      setState(() => _session = session);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _start(String quality) async {
    final session = _session;
    if (session == null) return;
    setState(() {
      _error = null;
      _job = const StatusHdJob(state: 'queued', percent: 0);
    });
    try {
      final job = await _hd.render(session.code, quality);
      if (!mounted) return;
      setState(() => _job = job);
      _poll();
    } catch (e) {
      if (mounted) {
        setState(() {
          _job = null;
          _error = e.toString();
        });
      }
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
        if (!job.isRunning) timer.cancel();
      } catch (e) {
        if (!mounted) return;
        setState(() => _error = e.toString());
        timer.cancel();
      }
    });
  }

  Future<void> _open(Uri uri) async {
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok && mounted) zavToast(context, 'Tidak bisa membuka link');
    } catch (e) {
      if (mounted) zavToast(context, e.toString());
    }
  }

  void _reset() {
    _timer?.cancel();
    setState(() {
      _file = null;
      _fileName = '';
      _fileSize = 0;
      _session = null;
      _job = null;
      _error = null;
      _uploading = false;
      _uploadProgress = 0;
    });
  }

  static String _fmt(int bytes) {
    if (bytes >= 1048576) return '${(bytes / 1048576).toStringAsFixed(1)} MB';
    return '${(bytes / 1024).toStringAsFixed(0)} KB';
  }

  static String _dur(int seconds) {
    final m = seconds ~/ 60;
    return '$m:${(seconds % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final line = dark ? ZavColors.darkInk : ZavColors.ink;
    final sub = dark ? const Color(0xFFB4B4B8) : ZavColors.mutedFg;
    final session = _session;
    final job = _job;

    return Scaffold(
      body: DotBackground(
        child: SafeArea(
          child: Column(
            children: [
              NeoHeader(
                title: 'Status HD',
                actions: [
                  IconSquare(
                    icon: Icons.close,
                    onTap: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 18, 16, 40),
                  children: [
                    NeoCard(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('VIDEO JADI STATUS HD',
                              style: TextStyle(
                                  fontFamily: 'Anton',
                                  fontSize: 18,
                                  letterSpacing: 0.4,
                                  color: line)),
                          const SizedBox(height: 6),
                          Text(
                            'Upload videonya di sini, pilih 1080p/720p 60fps. '
                            'Server yang render (ffmpeg), bot WhatsApp yang '
                            'kirim hasilnya balik ke chat kamu.',
                            style: TextStyle(
                                fontFamily: 'DMMono',
                                fontSize: 10.5,
                                height: 1.55,
                                color: sub),
                          ),
                          // Cek videonya dulu: preview lokal ikut rasio asli
                          // (portrait/landscape/1:1), bukan kotak 16:9 tetap.
                          if (_file != null) ...[
                            const SizedBox(height: 12),
                            _VideoPreviewCard(file: _file!),
                          ],
                          const SizedBox(height: 12),
                          if (session == null) ...[
                            NeoButton(
                              label: _file == null ? 'Pilih video' : 'Ganti video',
                              icon: Icons.video_library_outlined,
                              expand: true,
                              onTap: _pick,
                            ),
                            if (_file != null) ...[
                              const SizedBox(height: 8),
                              Text(
                                '$_fileName · ${_fmt(_fileSize)}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontFamily: 'DMMono',
                                    fontSize: 10,
                                    color: sub),
                              ),
                              const SizedBox(height: 10),
                              NeoButton(
                                label: _uploading
                                    ? 'Upload ${(_uploadProgress * 100).toStringAsFixed(0)}%'
                                    : 'Upload ke server',
                                icon: Icons.cloud_upload_outlined,
                                filled: true,
                                expand: true,
                                busy: _uploading,
                                onTap: _uploading ? null : _upload,
                              ),
                              if (_uploading) ...[
                                const SizedBox(height: 10),
                                ClipRRect(
                                  child: LinearProgressIndicator(
                                    value: _uploadProgress == 0 ? null : _uploadProgress,
                                    minHeight: 10,
                                    backgroundColor:
                                        dark ? ZavColors.darkMuted : ZavColors.muted,
                                    color: ZavColors.accent,
                                  ),
                                ),
                              ],
                            ],
                          ] else ...[
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'KODE',
                                    style: TextStyle(
                                        fontFamily: 'DMMono',
                                        fontSize: 10,
                                        letterSpacing: 1,
                                        color: sub),
                                  ),
                                ),
                                NeoButton(
                                  label: 'Salin',
                                  small: true,
                                  icon: Icons.copy,
                                  onTap: () {
                                    Clipboard.setData(
                                        ClipboardData(text: session.code));
                                    zavToast(context, 'Kode disalin');
                                  },
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              session.code,
                              style: TextStyle(
                                  fontFamily: 'Anton',
                                  fontSize: 30,
                                  letterSpacing: 6,
                                  color: line),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${session.width}×${session.height} · '
                              '${_dur(session.duration)} · ${_fmt(session.size)}'
                              '${session.audio ? ' · audio' : ''}',
                              style: TextStyle(
                                  fontFamily: 'DMMono',
                                  fontSize: 9.5,
                                  color: sub),
                            ),
                            const SizedBox(height: 10),
                            // Tombol ini selalu ada: kirim kode ke bot untuk
                            // minta videonya (bot bilang "masih render" kalau
                            // belum selesai). Sembunyikan waktu render selesai
                            // supaya tidak dobel dengan tombol di bagian SELESAI.
                            if (job?.isDone != true) ...[
                              NeoButton(
                                label: 'Kirim kode ke bot',
                                icon: Icons.chat_bubble_outline,
                                expand: true,
                                onTap: () => _open(
                                    Uri.parse(_hd.whatsappLink(session.code))),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Chat bot terbuka dengan ".statushd ${session.code}" '
                                'sudah terisi — tekan kirim.',
                                style: TextStyle(
                                    fontFamily: 'DMMono',
                                    fontSize: 9.5,
                                    height: 1.5,
                                    color: sub),
                              ),
                            ],
                            const SizedBox(height: 12),
                            if (job == null || job.isError) ...[
                              Row(
                                children: [
                                  Expanded(
                                    child: NeoButton(
                                      label: '1080p 60fps',
                                      small: true,
                                      filled: true,
                                      expand: true,
                                      onTap: () => _start('1080p60'),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: NeoButton(
                                      label: '720p 60fps',
                                      small: true,
                                      expand: true,
                                      onTap: () => _start('720p60'),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              NeoButton(
                                label: 'Ganti video',
                                icon: Icons.refresh,
                                small: true,
                                expand: true,
                                onTap: _reset,
                              ),
                            ],
                            if (job != null && (job.isRunning || job.isError)) ...[
                              if (job.isError) ...[
                                ClipRRect(
                                  child: LinearProgressIndicator(
                                    value: 0,
                                    minHeight: 12,
                                    backgroundColor:
                                        dark ? ZavColors.darkMuted : ZavColors.muted,
                                    color: ZavColors.accent,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  'Gagal: ${job.error ?? 'render error'}',
                                  style: const TextStyle(
                                      fontFamily: 'DMMono',
                                      fontSize: 10,
                                      height: 1.5,
                                      color: ZavColors.accent),
                                ),
                              ] else
                                _RenderProgress(job: job, line: line, sub: sub),
                              if (job.isError) ...[
                                const SizedBox(height: 8),
                                NeoButton(
                                  label: 'Coba kualitas lain',
                                  small: true,
                                  expand: true,
                                  onTap: () => setState(() => _job = null),
                                ),
                              ],
                            ],
                            if (job != null && job.isDone) ...[
                              Text('SELESAI — KIRIM KODE KE BOT',
                                  style: TextStyle(
                                      fontFamily: 'Anton',
                                      fontSize: 14,
                                      letterSpacing: 0.4,
                                      color: line)),
                              const SizedBox(height: 8),
                              NeoButton(
                                label: 'Kirim kode ke bot',
                                icon: Icons.chat_bubble_outline,
                                filled: true,
                                expand: true,
                                onTap: () =>
                                    _open(Uri.parse(_hd.whatsappLink(session.code))),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'Bot balas videonya di chat. Teruskan ke Status '
                                '— jangan ditambah stiker/teks.',
                                style: TextStyle(
                                    fontFamily: 'DMMono',
                                    fontSize: 9.5,
                                    height: 1.5,
                                    color: sub),
                              ),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Expanded(
                                    child: NeoButton(
                                      label: 'Buka di web',
                                      small: true,
                                      icon: Icons.open_in_new,
                                      expand: true,
                                      onTap: () => _open(Uri.parse(
                                          '$kStatusHdApi?code=${session.code}')),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: NeoButton(
                                      label: 'Video baru',
                                      small: true,
                                      icon: Icons.add,
                                      expand: true,
                                      onTap: _reset,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ],
                          if (_error != null) ...[
                            const SizedBox(height: 10),
                            Text(_error!,
                                style: const TextStyle(
                                    fontFamily: 'DMMono',
                                    fontSize: 10,
                                    height: 1.5,
                                    color: ZavColors.accent)),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text('CARA PAKAI',
                        style: TextStyle(
                            fontFamily: 'Anton',
                            fontSize: 15,
                            letterSpacing: 0.5,
                            color: line)),
                    const SizedBox(height: 10),
                    _step(context, '1',
                        'Pilih video di app ini, tekan Upload. Server bikin kode '
                            'buat videonya.'),
                    _step(context, '2',
                        'Pilih 1080p 60fps atau 720p 60fps, tunggu progress '
                            'render selesai.'),
                    _step(context, '3',
                        'Tekan "Kirim ke WhatsApp" → chat bot terbuka dengan '
                            'kode terisi → tekan kirim.'),
                    _step(context, '4',
                        'Bot membalas videonya. Teruskan ke Status, jangan '
                            'ditambah stiker/teks.'),
                    const SizedBox(height: 18),
                    Text('BIAR TIDAK KEKOMPRES',
                        style: TextStyle(
                            fontFamily: 'Anton',
                            fontSize: 15,
                            letterSpacing: 0.5,
                            color: line)),
                    const SizedBox(height: 10),
                    NeoCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _bullet(line, 'Setelan WhatsApp → Penyimpanan dan '
                              'data → Kualitas unggahan media → HD.'),
                          _bullet(line, 'Jangan tambah stiker, teks, emoji, '
                              'atau filter — WhatsApp langsung re-encode.'),
                          _bullet(line, 'Jangan upload ulang dari galeri. '
                              'Dari chat: tekan lama video → Teruskan → Status.'),
                          _bullet(line, 'Status video dibatasi ±60 detik, '
                              'potong dulu kalau lebih.'),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _step(BuildContext context, String n, String text) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final line = dark ? ZavColors.darkInk : ZavColors.ink;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: NeoCard(
        padding: const EdgeInsets.all(12),
        offset: ZavTheme.shadowBtn,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 26,
              height: 26,
              alignment: Alignment.center,
              color: ZavColors.accent,
              child: Text(n,
                  style: const TextStyle(
                      fontFamily: 'Anton',
                      fontSize: 14,
                      color: Colors.white)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(text,
                  style: TextStyle(
                      fontFamily: 'DMMono',
                      fontSize: 11,
                      height: 1.55,
                      color: line)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _bullet(Color line, String text) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('›  ',
                style: TextStyle(
                    fontFamily: 'DMMono',
                    fontSize: 11,
                    color: ZavColors.accent,
                    fontWeight: FontWeight.w700)),
            Expanded(
              child: Text(text,
                  style: TextStyle(
                      fontFamily: 'DMMono',
                      fontSize: 10.5,
                      height: 1.55,
                      color: line)),
            ),
          ],
        ),
      );
}

/// Angka persen render yang bergerak: tween ke nilai baru tiap polling, jadi
/// kelihatan "hidup" (bukan angka yang lompat tiap 2 detik).
class _RenderProgress extends StatelessWidget {
  const _RenderProgress({required this.job, required this.line, required this.sub});

  final StatusHdJob job;
  final Color line;
  final Color sub;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: (job.percent.clamp(0, 100)) / 100),
              duration: const Duration(milliseconds: 700),
              curve: Curves.easeOutCubic,
              builder: (_, value, __) => Text(
                '${(value * 100).round().toString().padLeft(2, '0')}%',
                style: TextStyle(
                  fontFamily: 'Anton',
                  fontSize: 38,
                  height: 1,
                  letterSpacing: 1,
                  color: ZavColors.accent,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'RENDER ${(job.quality ?? '').toUpperCase()}',
                    style: TextStyle(
                      fontFamily: 'DMMono',
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.6,
                      color: line,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    job.state == 'queued'
                        ? 'Antre di server — sebentar lagi jalan.'
                        : 'Jangan tutup app. Di chat bot, kode ini masih '
                            'dibilang "lagi proses" sampai selesai.',
                    style: TextStyle(
                      fontFamily: 'DMMono',
                      fontSize: 9,
                      height: 1.45,
                      color: sub,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        ClipRRect(
          child: LinearProgressIndicator(
            value: job.percent <= 0 ? null : job.percent / 100,
            minHeight: 10,
            backgroundColor: dark ? ZavColors.darkMuted : ZavColors.muted,
            color: ZavColors.accent,
          ),
        ),
      ],
    );
  }
}

/// Preview video lokal sebelum di-upload, mengikuti rasio aslinya
/// (portrait/landscape/1:1) supaya bisa dicek dulu isinya.
class _VideoPreviewCard extends StatefulWidget {
  const _VideoPreviewCard({required this.file});

  final File file;

  @override
  State<_VideoPreviewCard> createState() => _VideoPreviewCardState();
}

class _VideoPreviewCardState extends State<_VideoPreviewCard> {
  VideoPlayerController? _vc;
  bool _ready = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      final vc = VideoPlayerController.file(widget.file);
      await vc.initialize();
      vc.setLooping(false);
      if (!mounted) {
        await vc.dispose();
        return;
      }
      setState(() {
        _vc = vc;
        _ready = true;
      });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void dispose() {
    _vc?.dispose();
    super.dispose();
  }

  Future<void> _toggle() async {
    final vc = _vc;
    if (vc == null) return;
    if (vc.value.position >= vc.value.duration) {
      await vc.seekTo(Duration.zero);
      await vc.play();
      return;
    }
    if (vc.value.isPlaying) {
      await vc.pause();
    } else {
      await vc.play();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_failed || !_ready || _vc == null) {
      return Container(
        height: 120,
        color: Colors.black,
        alignment: Alignment.center,
        child: Text(
          _failed ? 'Preview tidak tersedia' : 'Menyiapkan preview…',
          style: const TextStyle(
              fontFamily: 'DMMono', fontSize: 10, color: Colors.white70),
        ),
      );
    }
    final vc = _vc!;
    final aspect = vc.value.aspectRatio > 0 ? vc.value.aspectRatio : 16 / 9;
    final maxH = MediaQuery.sizeOf(context).height * 0.5;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final natural = width / aspect;
        final capped = natural > maxH;
        return GestureDetector(
          onTap: _toggle,
          child: Container(
            width: double.infinity,
            height: capped ? maxH : natural,
            color: Colors.black,
            child: Stack(
              alignment: Alignment.center,
              children: [
                SizedBox.expand(
                  child: FittedBox(
                    fit: capped ? BoxFit.cover : BoxFit.contain,
                    child: SizedBox(
                      width: vc.value.size.width <= 0 ? 720 : vc.value.size.width,
                      height: vc.value.size.height <= 0 ? 1280 : vc.value.size.height,
                      child: VideoPlayer(vc),
                    ),
                  ),
                ),
                ValueListenableBuilder<VideoPlayerValue>(
                  valueListenable: vc,
                  builder: (context, value, _) {
                    if (value.isPlaying) return const SizedBox.shrink();
                    return Container(
                      width: 46,
                      height: 46,
                      color: ZavColors.accent,
                      child: const Icon(Icons.play_arrow,
                          size: 28, color: Colors.white),
                    );
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
