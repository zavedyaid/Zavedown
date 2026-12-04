import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';

import '../core/anim.dart';
import '../core/theme.dart';
import '../core/ui.dart';
import '../models/media.dart';
import '../services/config.dart';
import '../services/download_manager.dart';
import '../services/history_store.dart';
import '../services/http_client.dart';
import '../services/slideshow.dart';
import '../services/updater.dart';
import 'queue_screen.dart';
import 'update_screen.dart';

enum _Priority { low, medium, high }

class ResultScreen extends StatefulWidget {
  const ResultScreen({
    super.key,
    required this.result,
    required this.config,
    required this.manager,
  });
  final MediaResult result;
  final AppConfig config;
  final DownloadManager manager;

  @override
  State<ResultScreen> createState() => _ResultScreenState();
}

class _ResultScreenState extends State<ResultScreen> {
  final Map<int, DownloadTask> _tasks = {};

  /// Ukuran file hasil "cek dulu" (HEAD / Range) untuk opsi yang tidak
  /// membawa size dari resolver.
  final Map<int, String> _sizes = {};
  final SlideBundle _slides = SlideBundle();
  List<File>? _slideFiles;
  bool _slideBusy = false;
  String _slideStatus = '';
  int _selected = 0;
  _Priority _priority = _Priority.high;
  /// Aspect ratio reported by the video player, so the preview box matches
  /// the video instead of a fixed frame.
  double? _videoAspect;
  DateTime? _scheduled;

  @override
  void initState() {
    super.initState();
    _selected = _defaultIndex();
  }

  /// Pilihan awal mengikuti setelan "Kualitas default": otomatis (video HD
  /// bersih), terbaik, HD, SD, audio, atau label persis dari provider.
  int _defaultIndex() {
    final ds = widget.result.downloads;
    int? firstWhere(bool Function(DownloadOption) test) {
      for (var i = 0; i < ds.length; i++) {
        if (test(ds[i])) return i;
      }
      return null;
    }

    final cleanVideo = firstWhere((d) => d.isVideo && !d.watermark);
    final clean = firstWhere((d) => !d.watermark);
    final pref = widget.config.defaultQuality.toLowerCase();
    switch (pref) {
      case 'audio':
        return firstWhere((d) => d.isAudio) ?? 0;
      case 'hd':
        return firstWhere((d) =>
                (d.quality ?? '').toLowerCase().contains('hd') && !d.watermark) ??
            cleanVideo ??
            clean ??
            0;
      case 'sd':
        return firstWhere((d) =>
                (d.quality ?? '').toLowerCase().contains('sd') && !d.watermark) ??
            cleanVideo ??
            clean ??
            0;
      case 'best':
        return firstWhere((d) => !d.watermark && !d.isImage) ?? clean ?? 0;
      case 'auto':
        return cleanVideo ?? clean ?? 0;
      default:
        return firstWhere((d) =>
                (d.quality ?? '').toLowerCase() == pref ||
                d.label.toLowerCase().contains(pref)) ??
            cleanVideo ??
            0;
    }
  }

  /// Salin semua URL unduhan (satu per baris) untuk dipakai di browser/IDM.
  void _copyAllLinks() {
    final links = widget.result.downloads.map((o) => o.url).join('\n');
    Clipboard.setData(ClipboardData(text: links));
    zavToast(context, '${widget.result.downloads.length} link disalin');
  }

  void _copyTitle() {
    Clipboard.setData(ClipboardData(text: widget.result.title));
    zavToast(context, 'Judul disalin');
  }

  Future<void> _shareSource() async {
    final url = widget.result.sourceUrl;
    if (url == null || url.isEmpty) {
      zavToast(context, 'Link sumber tidak tersedia');
      return;
    }
    await Share.share(url);
  }

  void _download() {
    final option = widget.result.downloads[_selected];
    if (_tasks[_selected]?.isActive ?? false) return;
    final task = widget.manager.enqueue(widget.result, option);
    setState(() => _tasks[_selected] = task);
    zavToast(context, 'Masuk antrian unduhan · prioritas ${_priority.name}');
  }

  Future<void> _pickSchedule() async {
    final now = TimeOfDay.now();
    final t = await showTimePicker(context: context, initialTime: now);
    if (t == null) return;
    final at = DateTime.now()
        .copyWith(hour: t.hour, minute: t.minute, second: 0, millisecond: 0);
    final when = at.isAfter(DateTime.now()) ? at : at.add(const Duration(days: 1));
    setState(() => _scheduled = when);
  }

  void _schedule() {
    final at = _scheduled;
    if (at == null) {
      _pickSchedule();
      return;
    }
    final option = widget.result.downloads[_selected];
    widget.manager.schedule(widget.result, option, at);
    final hh = at.hour.toString().padLeft(2, '0');
    final mm = at.minute.toString().padLeft(2, '0');
    zavToast(context, 'Dijadwalkan jam $hh:$mm');
    setState(() => _scheduled = null);
  }

  // ------------------------------------------------------------ slide tools

  Future<List<File>> _loadSlides() async {
    final cached = _slideFiles;
    if (cached != null) return cached;
    final files = await _slides.fetchSlides(
      widget.result,
      onProgress: (done, total) {
        if (mounted) setState(() => _slideStatus = 'Mengunduh foto $done/$total');
      },
    );
    _slideFiles = files;
    return files;
  }

  Future<void> _runSlideTask(Future<File> Function(List<File>) task,
      {required String ext}) async {
    if (_slideBusy) return;
    setState(() {
      _slideBusy = true;
      _slideStatus = 'Menyiapkan foto…';
    });
    try {
      final files = await _loadSlides();
      if (mounted) setState(() => _slideStatus = ext == 'zip'
          ? 'Membuat ZIP…'
          : 'Merender video…');
      final out = await task(files);
      await widget.manager.history.add(HistoryRecord(
        title: widget.result.title,
        platform: widget.result.platform,
        path: out.path,
        ext: ext,
        bytes: await out.length(),
        savedAt: DateTime.now(),
        thumbnail: widget.result.thumbnail,
        sourceUrl: widget.result.sourceUrl,
        quality: ext == 'zip' ? 'slides' : 'slides-video',
      ));
      if (!mounted) return;
      zavToast(context, 'Tersimpan: ${out.path.split('/').last}');
    } catch (e) {
      if (mounted) zavToast(context, e.toString());
    } finally {
      if (mounted) {
        setState(() {
          _slideBusy = false;
          _slideStatus = '';
        });
      }
    }
  }

  Widget _slideTools(bool dark) {
    final line = dark ? ZavColors.darkInk : ZavColors.ink;
    return NeoCard(
      padding: const EdgeInsets.all(12),
      offset: ZavTheme.shadowBtn,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('FOTO / SLIDE',
                  style: TextStyle(
                      fontFamily: 'Anton',
                      fontSize: 14,
                      letterSpacing: 0.5,
                      color: line)),
              const Spacer(),
              NeoTag(
                label: '${widget.result.slides.length} foto',
                icon: Icons.photo_library_outlined,
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Simpan semua foto sebagai ZIP, atau jadikan satu video MP4.',
            style: TextStyle(
                fontFamily: 'DMMono',
                fontSize: 10,
                height: 1.5,
                color: dark ? const Color(0xFFB4B4B8) : ZavColors.mutedFg),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: NeoButton(
                  label: 'Download ZIP',
                  icon: Icons.folder_zip_outlined,
                  small: true,
                  expand: true,
                  onTap: _slideBusy
                      ? null
                      : () => _runSlideTask(
                            (files) => _slides.zip(widget.result, files),
                            ext: 'zip',
                          ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: NeoButton(
                  label: 'Jadikan video',
                  icon: Icons.movie_filter_outlined,
                  small: true,
                  expand: true,
                  filled: true,
                  onTap: _slideBusy
                      ? null
                      : () => _runSlideTask(
                            (files) => _slides.renderVideo(
                              widget.result,
                              files,
                              secondsPerSlide: widget.config.slideSeconds,
                            ),
                            ext: 'mp4',
                          ),
                ),
              ),
            ],
          ),
          if (_slideBusy) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: 8),
                Text(_slideStatus,
                    style: const TextStyle(fontFamily: 'DMMono', fontSize: 10)),
              ],
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final result = widget.result;

    return Scaffold(
      body: DotBackground(
        child: SafeArea(
          child: Column(
            children: [
              NeoHeader(
                title: 'Hasil',
                actions: [
                  IconSquare(
                    icon: Icons.download_for_offline_outlined,
                    badge: widget.manager.activeCount,
                    onTap: () => Navigator.of(context).push(
                      zavRoute(QueueScreen(manager: widget.manager)),
                    ),
                  ),
                  IconSquare(icon: Icons.close, onTap: () => Navigator.of(context).pop()),
                ],
              ),
              Expanded(
                // Only the format cards and the action row depend on the
                // download queue. Wrapping the whole page made every progress
                // tick rebuild the video preview and the comment list — that
                // is what made scrolling and playback feel stuttery.
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 18, 16, 40),
                  children: [
                    _preview(dark),
                    if (result.isSlideshow) ...[
                      const SizedBox(height: 12),
                      _slideTools(dark),
                    ],
                    const SizedBox(height: 16),
                    _authorCard(dark),
                    if (result.stats != null && !result.stats!.isEmpty) ...[
                      const SizedBox(height: 12),
                      _statsRow(dark),
                    ],
                    const SizedBox(height: 16),
                    _captionCard(dark),
                    if (result.comments.isNotEmpty) ...[
                      const SizedBox(height: 22),
                      _comments(dark),
                    ],
                    const SizedBox(height: 22),
                    _queueScope(() => _formatSection(dark)),
                    const SizedBox(height: 20),
                    _prioritySection(dark),
                    const SizedBox(height: 20),
                    _scheduleSection(dark),
                    const SizedBox(height: 20),
                    _queueScope(_actionRow),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Rebuilds only this slice when the queue reports progress.
  Widget _queueScope(Widget Function() build) =>
      ListenableBuilder(listenable: widget.manager, builder: (_, __) => build());

  // ---------------------------------------------------------------- preview

  Widget _preview(bool dark) {
    final r = widget.result;
    Widget child;
    if (r.slides.isNotEmpty) {
      child = _SlideShow(images: r.slides);
    } else if (r.previewVideo != null) {
      // The preview box follows the video's own shape (9:16 reel vs 16:9
      // landscape) instead of a fixed 16:11 frame with black bars.
      child = _VideoPreview(
        url: r.previewVideo!.url,
        poster: r.thumbnail,
        onAspect: (a) {
          if (!mounted) return;
          final clamped = a.clamp(0.5, 2.4).toDouble();
          if ((_videoAspect ?? 0) - clamped < 0.01) return;
          setState(() => _videoAspect = clamped);
        },
      );
    } else if (r.animatedThumbnail != null && r.animatedThumbnail!.isNotEmpty) {
      child = Image.network(r.animatedThumbnail!,
          headers: imageHeaders(),
          fit: BoxFit.contain, errorBuilder: (_, e, s) => _placeholder(dark));
    } else if (r.thumbnail != null && r.thumbnail!.isNotEmpty) {
      child = Image.network(r.thumbnail!,
          headers: imageHeaders(),
          fit: BoxFit.cover,
          cacheWidth: 1080,
          filterQuality: FilterQuality.low,
          errorBuilder: (_, e, s) => _placeholder(dark));
    } else {
      child = _placeholder(dark);
    }

    return NeoCard(
      padding: const EdgeInsets.all(0),
      child: ClipRect(
        child: r.previewVideo != null
            ? LayoutBuilder(
                builder: (context, constraints) {
                  // Kotak preview mengikuti rasio video: 9:16 jadi tinggi,
                  // 16:9 lebar, 1:1 kotak. Tidak ada bar hitam di kiri/kanan
                  // atau atas/bawah seperti frame 16:11 tetap sebelumnya.
                  final aspect = _videoAspect ?? 16 / 9;
                  final width = constraints.maxWidth;
                  final natural = width <= 0 ? 0.0 : width / aspect;
                  final maxH = MediaQuery.sizeOf(context).height * 0.9;
                  final capped = natural > maxH;
                  return SizedBox(
                    width: double.infinity,
                    height: capped ? maxH : natural,
                    child: _VideoPreview(
                      url: r.previewVideo!.url,
                      headers: r.previewVideo!.headers,
                      poster: r.thumbnail,
                      fill: capped,
                      onAspect: (a) {
                        if (!mounted) return;
                        final clamped = a.clamp(0.4, 2.6).toDouble();
                        if ((_videoAspect ?? 0) - clamped < 0.01) return;
                        setState(() => _videoAspect = clamped);
                      },
                    ),
                  );
                },
              )
            : AspectRatio(aspectRatio: 16 / 11, child: child),
      ),
    );
  }

  Widget _placeholder(bool dark) => Container(
        color: dark ? ZavColors.darkMuted : ZavColors.muted,
        child: const Center(
          child: Icon(Icons.movie_creation_outlined, size: 40, color: ZavColors.accent),
        ),
      );

  // ---------------------------------------------------------------- author

  Widget _authorCard(bool dark) {
    final r = widget.result;
    final line = dark ? ZavColors.darkInk : ZavColors.ink;
    return NeoCard(
      padding: const EdgeInsets.all(12),
      offset: ZavTheme.shadowBtn,
      child: Row(
        children: [
          _Avatar(url: r.authorAvatar, size: 44, fallback: r.author),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  r.author ?? 'Tidak diketahui',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontFamily: 'Anton', fontSize: 16, letterSpacing: 0.3, color: line),
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    if (r.authorHandle != null)
                      Text(r.authorHandle!,
                          style: const TextStyle(
                              fontFamily: 'DMMono',
                              fontSize: 11,
                              color: ZavColors.accent,
                              fontWeight: FontWeight.w500)),
                    const SizedBox(width: 8),
                    NeoTag(label: r.platform, icon: Icons.public),
                    const SizedBox(width: 6),
                    if (r.durationLabel.isNotEmpty)
                      NeoTag(label: r.durationLabel, icon: Icons.timer),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ----------------------------------------------------------------- stats

  Widget _statsRow(bool dark) {
    final s = widget.result.stats!;
    final items = <(IconData, String, int?)>[
      (Icons.visibility_outlined, 'Views', s.views),
      (Icons.favorite_border, 'Likes', s.likes),
      (Icons.mode_comment_outlined, 'Comments', s.comments),
      (Icons.share_outlined, 'Shares', s.shares),
    ];
    final line = dark ? ZavColors.darkInk : ZavColors.ink;
    return NeoCard(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
      offset: ZavTheme.shadowBtn,
      child: Row(
        children: [
          for (final (icon, label, value) in items)
            Expanded(
              child: Column(
                children: [
                  Icon(icon, size: 17, color: ZavColors.accent),
                  const SizedBox(height: 5),
                  AnimatedCount(
                    value,
                    style: TextStyle(
                        fontFamily: 'Anton',
                        fontSize: 15,
                        letterSpacing: 0.3,
                        color: line),
                  ),
                  const SizedBox(height: 1),
                  Text(label.toUpperCase(),
                      style: TextStyle(
                          fontFamily: 'DMMono',
                          fontSize: 8.5,
                          letterSpacing: 0.4,
                          color: dark ? const Color(0xFFB4B4B8) : ZavColors.mutedFg)),
                ],
              ),
            ),
        ],
      ),
    );
  }

  // --------------------------------------------------------------- caption

  Widget _captionCard(bool dark) {
    final line = dark ? ZavColors.darkInk : ZavColors.ink;
    return NeoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('CAPTION',
                  style: TextStyle(
                      fontFamily: 'Anton',
                      fontSize: 14,
                      letterSpacing: 0.5,
                      color: line)),
              const Spacer(),
              GestureDetector(
                onTap: () {
                  Clipboard.setData(ClipboardData(text: widget.result.title));
                  zavToast(context, 'Caption disalin');
                },
                child: const Row(
                  children: [
                    Icon(Icons.copy, size: 13, color: ZavColors.accent),
                    SizedBox(width: 5),
                    Text('SALIN CAPTION',
                        style: TextStyle(
                            fontFamily: 'DMMono',
                            fontSize: 10.5,
                            fontWeight: FontWeight.w500,
                            color: ZavColors.accent)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            widget.result.title,
            style: TextStyle(
                fontFamily: 'DMMono',
                fontSize: 11.5,
                height: 1.6,
                color: dark ? const Color(0xFFB4B4B8) : ZavColors.mutedFg),
          ),
          if (widget.result.musicTitle != null) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                const Icon(Icons.music_note, size: 13, color: ZavColors.accent),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(widget.result.musicTitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontFamily: 'DMMono',
                          fontSize: 10.5,
                          color: dark ? const Color(0xFFB4B4B8) : ZavColors.mutedFg)),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  // -------------------------------------------------------------- comments

  Widget _comments(bool dark) {
    final line = dark ? ZavColors.darkInk : ZavColors.ink;
    final top = widget.result.comments.take(3).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text('3 KOMENTAR TERATAS',
                style: TextStyle(
                    fontFamily: 'Anton',
                    fontSize: 15,
                    letterSpacing: 0.5,
                    color: line)),
            const SizedBox(width: 8),
            Text('(like terbanyak)',
                style: TextStyle(
                    fontFamily: 'DMMono',
                    fontSize: 9.5,
                    color: dark ? const Color(0xFFB4B4B8) : ZavColors.mutedFg)),
          ],
        ),
        const SizedBox(height: 12),
        for (final c in top)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: NeoCard(
              padding: const EdgeInsets.all(12),
              offset: ZavTheme.shadowBtn,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _Avatar(url: c.avatar, size: 34, fallback: c.author),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(c.author,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      fontFamily: 'DMMono',
                                      fontSize: 11,
                                      fontWeight: FontWeight.w500,
                                      color: line)),
                            ),
                            if (c.handle != null) ...[
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(c.handle!,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                        fontFamily: 'DMMono',
                                        fontSize: 9.5,
                                        color: dark
                                            ? const Color(0xFFB4B4B8)
                                            : ZavColors.mutedFg)),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 5),
                        Text(c.text,
                            style: TextStyle(
                                fontFamily: 'DMMono',
                                fontSize: 11,
                                height: 1.5,
                                color: dark ? const Color(0xFFE6E6E6) : ZavColors.ink)),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            const Icon(Icons.favorite, size: 11, color: ZavColors.accent),
                            const SizedBox(width: 4),
                            Text('${formatCount(c.likes)} suka',
                                style: TextStyle(
                                    fontFamily: 'DMMono',
                                    fontSize: 9.5,
                                    color: dark
                                        ? const Color(0xFFB4B4B8)
                                        : ZavColors.mutedFg)),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  // ------------------------------------------------------- format & quality

  /// Cek ukuran sebelum mengunduh: banyak CDN tidak mengirim size di metadata
  /// resolver, tapi menjawab HEAD (atau GET Range 0-0) dengan content-length.
  Future<void> _probeSize(int index, DownloadOption o) async {
    setState(() => _sizes[index] = '…');
    try {
      var total = 0;
      final head = http.Request('HEAD', Uri.parse(o.url));
      head.headers['User-Agent'] = kBrowserUA;
      if (o.headers != null) head.headers.addAll(o.headers!);
      try {
        final res =
            await httpClient.send(head).timeout(const Duration(seconds: 12));
        total = res.contentLength ?? 0;
        if (total <= 0) {
          total = int.tryParse(res.headers['content-length'] ?? '') ?? 0;
        }
      } catch (_) {}

      if (total <= 0) {
        final get = http.Request('GET', Uri.parse(o.url));
        get.headers['User-Agent'] = kBrowserUA;
        get.headers['Range'] = 'bytes=0-0';
        if (o.headers != null) get.headers.addAll(o.headers!);
        final res =
            await httpClient.send(get).timeout(const Duration(seconds: 15));
        final range = res.headers['content-range'] ?? '';
        final m = RegExp(r'/(\d+)$').firstMatch(range);
        if (m != null) total = int.tryParse(m.group(1)!) ?? 0;
        // Jangan buang body tanpa dibaca: tutup stream.
        await res.stream.drain<void>();
      }

      if (!mounted) return;
      setState(() {
        _sizes[index] = total > 0 ? formatBytes(total) : 'tidak diketahui';
      });
    } catch (e) {
      if (mounted) setState(() => _sizes[index] = 'gagal cek');
    }
  }

  Widget _formatSection(bool dark) {
    final line = dark ? ZavColors.darkInk : ZavColors.ink;
    final ds = widget.result.downloads;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text('SELECT DOWNLOAD FORMAT & QUALITY',
                  style: TextStyle(
                      fontFamily: 'Anton',
                      fontSize: 15,
                      letterSpacing: 0.4,
                      color: line)),
            ),
            GestureDetector(
              onTap: _copyTitle,
              child: const Text('JUDUL',
                  style: TextStyle(
                      fontFamily: 'DMMono',
                      fontSize: 9.5,
                      fontWeight: FontWeight.w500,
                      color: ZavColors.accent)),
            ),
            const SizedBox(width: 12),
            GestureDetector(
              onTap: _shareSource,
              child: const Text('BAGIKAN',
                  style: TextStyle(
                      fontFamily: 'DMMono',
                      fontSize: 9.5,
                      fontWeight: FontWeight.w500,
                      color: ZavColors.accent)),
            ),
            const SizedBox(width: 12),
            GestureDetector(
              onTap: _copyAllLinks,
              child: const Text('SALIN SEMUA',
                  style: TextStyle(
                      fontFamily: 'DMMono',
                      fontSize: 9.5,
                      fontWeight: FontWeight.w500,
                      color: ZavColors.accent)),
            ),
          ],
        ),
        const SizedBox(height: 12),
        for (var i = 0; i < ds.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _formatCard(ds[i], i),
          ),
      ],
    );
  }

  Widget _formatCard(DownloadOption o, int index) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final line = dark ? ZavColors.darkInk : ZavColors.ink;
    final selected = _selected == index;
    final icon = o.isAudio
        ? Icons.music_note
        : o.isImage
            ? Icons.image_outlined
            : Icons.videocam_outlined;
    final title = o.isAudio
        ? 'Audio MP3'
        : o.watermark
            ? 'Video Standard'
            : (o.quality == 'hd' ? 'Video HD' : 'Video ${o.quality?.toUpperCase() ?? ''}');
    final sub = o.isAudio
        ? 'High Quality Music'
        : o.watermark
            ? 'Watermarked Mode'
            : 'No Watermark';

    final task = _tasks[index];

    return GestureDetector(
      onTap: () => setState(() => _selected = index),
      behavior: HitTestBehavior.opaque,
      child: NeoCard(
        padding: const EdgeInsets.all(12),
        offset: ZavTheme.shadowBtn,
        color: selected ? ZavColors.accent : null,
        borderColor: line,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 20, color: selected ? Colors.white : ZavColors.accent),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title,
                          style: TextStyle(
                              fontFamily: 'Anton',
                              fontSize: 15,
                              letterSpacing: 0.3,
                              color: selected ? Colors.white : line)),
                      const SizedBox(height: 2),
                      Text(sub,
                          style: TextStyle(
                              fontFamily: 'DMMono',
                              fontSize: 10,
                              color: selected
                                  ? Colors.white.withValues(alpha: 0.9)
                                  : (dark ? const Color(0xFFB4B4B8) : ZavColors.mutedFg))),
                      GestureDetector(
                        onTap: () => launchUrl(Uri.parse(o.url),
                            mode: LaunchMode.externalApplication),
                        child: Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text('BUKA DI BROWSER',
                              style: TextStyle(
                                  fontFamily: 'DMMono',
                                  fontSize: 8.5,
                                  fontWeight: FontWeight.w500,
                                  color: selected
                                      ? Colors.white.withValues(alpha: 0.9)
                                      : ZavColors.accent)),
                        ),
                      ),
                    ],
                  ),
                ),
                if (o.size != null)
                  Text(o.size!,
                      style: TextStyle(
                          fontFamily: 'DMMono',
                          fontSize: 9.5,
                          color: selected
                              ? Colors.white.withValues(alpha: 0.9)
                              : (dark ? const Color(0xFFB4B4B8) : ZavColors.mutedFg)))
                else if (_sizes[index] != null)
                  Text(_sizes[index]!,
                      style: TextStyle(
                          fontFamily: 'DMMono',
                          fontSize: 9.5,
                          color: selected
                              ? Colors.white.withValues(alpha: 0.9)
                              : (dark ? const Color(0xFFB4B4B8) : ZavColors.mutedFg)))
                else
                  GestureDetector(
                    onTap: () => _probeSize(index, o),
                    child: Text('CEK UKURAN',
                        style: TextStyle(
                            fontFamily: 'DMMono',
                            fontSize: 8.5,
                            fontWeight: FontWeight.w500,
                            color: selected ? Colors.white : ZavColors.accent)),
                  ),
                const SizedBox(width: 8),
                Container(
                  width: 20,
                  height: 20,
                  decoration: BoxDecoration(
                    color: selected ? Colors.white : Colors.transparent,
                    border: Border.all(
                        color: selected ? Colors.white : line, width: 2),
                  ),
                  child: selected
                      ? const Icon(Icons.check, size: 14, color: ZavColors.accent)
                      : null,
                ),
              ],
            ),
            if (task?.status == TaskStatus.downloading && task?.progress != null) ...[
              const SizedBox(height: 10),
              LinearProgressIndicator(
                value: task!.progress!.fraction,
                minHeight: 7,
                backgroundColor: (selected ? Colors.white : ZavColors.accent)
                    .withValues(alpha: 0.2),
                valueColor: AlwaysStoppedAnimation(
                    selected ? Colors.white : ZavColors.accent),
              ),
              const SizedBox(height: 5),
              // Same read-out as the APK updater: percent, size, speed.
              Text(
                [task.progress!.detailLine, ?task.stage].join('  ·  '),
                style: TextStyle(
                  fontFamily: 'DMMono',
                  fontSize: 9.5,
                  color: selected
                      ? Colors.white.withValues(alpha: 0.9)
                      : (dark ? const Color(0xFFB4B4B8) : ZavColors.mutedFg),
                ),
              ),
            ],
            if (task?.status == TaskStatus.done && task?.path != null) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  NeoButton(
                    label: 'Buka',
                    icon: Icons.open_in_new,
                    small: true,
                    onTap: () => OpenFilex.open(task!.path!),
                  ),
                  const SizedBox(width: 8),
                  NeoButton(
                    label: 'Bagikan',
                    icon: Icons.share,
                    small: true,
                    onTap: () => Share.shareXFiles([XFile(task!.path!)]),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  // -------------------------------------------------------------- priority

  Widget _prioritySection(bool dark) {
    final line = dark ? ZavColors.darkInk : ZavColors.ink;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('DOWNLOAD PRIORITY',
            style: TextStyle(
                fontFamily: 'Anton',
                fontSize: 15,
                letterSpacing: 0.4,
                color: line)),
        const SizedBox(height: 4),
        Text(
          'Atur alokasi bandwidth unduhan.',
          style: TextStyle(
              fontFamily: 'DMMono',
              fontSize: 10,
              color: dark ? const Color(0xFFB4B4B8) : ZavColors.mutedFg),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            for (final p in _Priority.values) ...[
              Expanded(child: _priorityChip(p)),
              if (p != _Priority.high) const SizedBox(width: 8),
            ],
          ],
        ),
      ],
    );
  }

  Widget _priorityChip(_Priority p) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final line = dark ? ZavColors.darkInk : ZavColors.ink;
    final selected = _priority == p;
    final label = switch (p) {
      _Priority.low => 'Low',
      _Priority.medium => 'Medium',
      _Priority.high => 'High',
    };
    return GestureDetector(
      onTap: () => setState(() => _priority = p),
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 11),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? ZavColors.accent : Colors.transparent,
          border: Border.all(color: line, width: 2),
        ),
        child: Text(label.toUpperCase(),
            style: TextStyle(
                fontFamily: 'DMMono',
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
                letterSpacing: 0.5,
                color: selected ? Colors.white : line)),
      ),
    );
  }

  // -------------------------------------------------------------- schedule

  Widget _scheduleSection(bool dark) {
    final line = dark ? ZavColors.darkInk : ZavColors.ink;
    final at = _scheduled;
    final label = at == null
        ? 'Belum dijadwalkan'
        : 'Jam ${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('SCHEDULE DOWNLOAD TIME',
            style: TextStyle(
                fontFamily: 'Anton',
                fontSize: 15,
                letterSpacing: 0.4,
                color: line)),
        const SizedBox(height: 10),
        NeoCard(
          padding: const EdgeInsets.all(12),
          offset: ZavTheme.shadowBtn,
          onTap: _pickSchedule,
          child: Row(
            children: [
              const Icon(Icons.schedule, size: 18, color: ZavColors.accent),
              const SizedBox(width: 10),
              Expanded(
                child: Text(label,
                    style: TextStyle(
                        fontFamily: 'DMMono',
                        fontSize: 11.5,
                        color: dark ? const Color(0xFFB4B4B8) : ZavColors.mutedFg)),
              ),
              if (at != null)
                GestureDetector(
                  onTap: () => setState(() => _scheduled = null),
                  child: const Icon(Icons.close, size: 16, color: ZavColors.accent),
                )
              else
                Icon(Icons.chevron_right, size: 18, color: line),
            ],
          ),
        ),
      ],
    );
  }

  Widget _actionRow() {
    // A pending update disables every download entry point in the app.
    final pending = updateGate.value;
    final blocked = pending != null;
    return Row(
      children: [
        Expanded(
          child: DownloadGateButton(
            expand: true,
            busy: _tasks[_selected]?.isActive ?? false,
            onDownload: _download,
            onBlocked: () => checkAndPromptUpdate(context, widget.config),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: NeoButton(
            label: 'Schedule',
            icon: Icons.alarm,
            expand: true,
            onTap: blocked ? null : _schedule,
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------- avatars

class _Avatar extends StatelessWidget {
  const _Avatar({this.url, required this.size, this.fallback});
  final String? url;
  final double size;
  final String? fallback;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final line = dark ? ZavColors.darkInk : ZavColors.ink;
    final initial = (fallback?.trim().isNotEmpty ?? false)
        ? fallback!.trim().characters.first.toUpperCase()
        : '?';
    final placeholder = Container(
      color: dark ? ZavColors.darkMuted : ZavColors.muted,
      alignment: Alignment.center,
      child: Text(initial,
          style: TextStyle(fontFamily: 'Anton', fontSize: size * 0.42, color: line)),
    );
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        border: Border.all(color: line, width: 2),
        shape: BoxShape.circle,
      ),
      clipBehavior: Clip.antiAlias,
      child: url == null || url!.isEmpty
          ? placeholder
          : Image.network(url!, headers: imageHeaders(), fit: BoxFit.cover,
              errorBuilder: (_, e, s) => placeholder),
    );
  }
}

// ------------------------------------------------------------- slide show

class _SlideShow extends StatefulWidget {
  const _SlideShow({required this.images});
  final List<String> images;

  @override
  State<_SlideShow> createState() => _SlideShowState();
}

class _SlideShowState extends State<_SlideShow> {
  final _pc = PageController();
  int _page = 0;

  @override
  void dispose() {
    _pc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        PageView.builder(
          controller: _pc,
          itemCount: widget.images.length,
          onPageChanged: (i) => setState(() => _page = i),
          itemBuilder: (_, i) => Image.network(
            widget.images[i],
            headers: imageHeaders(),
            cacheWidth: 1080,
            filterQuality: FilterQuality.low,
            fit: BoxFit.contain,
            errorBuilder: (_, e, s) => const Center(
              child: Icon(Icons.broken_image_outlined, size: 32, color: ZavColors.accent),
            ),
          ),
        ),
        Positioned(
          top: 8,
          right: 8,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            color: ZavColors.ink,
            child: Text('${_page + 1}/${widget.images.length}',
                style: const TextStyle(
                    fontFamily: 'DMMono',
                    fontSize: 10,
                    fontWeight: FontWeight.w500,
                    color: Colors.white)),
          ),
        ),
        Positioned(
          bottom: 8,
          left: 0,
          right: 0,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < widget.images.length; i++)
                Container(
                  width: i == _page ? 18 : 6,
                  height: 6,
                  margin: const EdgeInsets.symmetric(horizontal: 2),
                  color: i == _page ? ZavColors.accent : ZavColors.mutedFg,
                ),
            ],
          ),
        ),
      ],
    );
  }
}

// ----------------------------------------------------------- video preview

class _VideoPreview extends StatefulWidget {
  const _VideoPreview({
    required this.url,
    this.headers,
    this.poster,
    this.fill = false,
    this.onAspect,
  });
  final String url;

  /// Referer/User-Agent from the resolver: TikTok's CDN and Pinterest refuse a
  /// bare player request with 403, which showed as "Preview tidak tersedia".
  final Map<String, String>? headers;
  final String? poster;

  /// Start in cover mode: the box is smaller than the video's real ratio, so
  /// contain would leave black bars.
  final bool fill;

  /// Fired once the player knows the real shape of the video (9:16, 16:9…).
  final ValueChanged<double>? onAspect;

  @override
  State<_VideoPreview> createState() => _VideoPreviewState();
}

class _VideoPreviewState extends State<_VideoPreview> {
  VideoPlayerController? _vc;
  bool _ready = false;
  bool _failed = false;

  double _volume = 1;
  bool _muted = false;
  bool _dragging = false;
  late bool _fill = widget.fill;

  /// Controls fade out a few seconds into playback and come back on any tap.
  /// Before this they sat on screen forever, eating a strip of the video.
  bool _controls = true;
  bool _wasPlaying = false;
  Timer? _hideTimer;
  static const _idle = Duration(seconds: 3);

  Future<void> _init() async {
    try {
      final vc = VideoPlayerController.networkUrl(
        Uri.parse(widget.url),
        httpHeaders: widget.headers ?? const {},
      );
      await vc.initialize();
      vc.setLooping(false);
      vc.addListener(_onTick);
      if (!mounted) {
        vc.dispose();
        return;
      }
      setState(() {
        _vc = vc;
        _ready = true;
      });
      final aspect = vc.value.aspectRatio;
      if (aspect > 0) widget.onAspect?.call(aspect);
      await vc.play();
      _armHide();
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  /// The controller ticks every frame; only react when play/pause flips, so
  /// this listener never triggers a rebuild by itself.
  void _onTick() {
    final vc = _vc;
    if (vc == null || !mounted) return;
    final playing = vc.value.isPlaying;
    if (playing == _wasPlaying) return;
    _wasPlaying = playing;
    if (playing) {
      _armHide();
    } else {
      _hideTimer?.cancel();
      if (!_controls) setState(() => _controls = true);
    }
  }

  void _armHide() {
    _hideTimer?.cancel();
    if (_dragging) return;
    _hideTimer = Timer(_idle, () {
      if (!mounted || _dragging) return;
      if (_vc?.value.isPlaying != true) return;
      setState(() => _controls = false);
    });
  }

  /// Pulls the controls back and restarts the idle timer when playing.
  void _showControls() {
    if (!_controls) setState(() => _controls = true);
    if (_vc?.value.isPlaying ?? false) _armHide();
  }

  void _onVideoTap() {
    if (!_controls) {
      _showControls();
      return;
    }
    _togglePlay();
  }

  Widget _ctrl(IconData icon, VoidCallback onTap, {String? tooltip}) {
    final button = GestureDetector(
      onTapDown: (_) => _showControls(),
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: Icon(icon, size: 20, color: Colors.white),
      ),
    );
    return tooltip == null ? button : Tooltip(message: tooltip, child: button);
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _vc?.removeListener(_onTick);
    _vc?.dispose();
    super.dispose();
  }

  Future<void> _togglePlay() async {
    final vc = _vc;
    if (vc == null) return;
    if (vc.value.position >= vc.value.duration) {
      await vc.seekTo(Duration.zero);
      await vc.play();
      _showControls();
      return;
    }
    if (vc.value.isPlaying) {
      await vc.pause();
      _showControls();
    } else {
      await vc.play();
      _showControls();
    }
  }

  Future<void> _skip(Duration delta) async {
    final vc = _vc;
    if (vc == null) return;
    _showControls();
    final target = vc.value.position + delta;
    final clamped = target < Duration.zero
        ? Duration.zero
        : (target > vc.value.duration ? vc.value.duration : target);
    await vc.seekTo(clamped);
  }

  Future<void> _toggleMute() async {
    final vc = _vc;
    if (vc == null) return;
    _showControls();
    final next = !_muted;
    setState(() => _muted = next);
    await vc.setVolume(next ? 0 : _volume);
  }

  Future<void> _setVolume(double v) async {
    final vc = _vc;
    if (vc == null) return;
    setState(() {
      _volume = v;
      _muted = v == 0;
    });
    await vc.setVolume(v);
  }

  static String _time(Duration d) {
    final total = d.inSeconds;
    final h = total ~/ 3600;
    final m = (total % 3600) ~/ 60;
    final s = total % 60;
    return h > 0
        ? '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}'
        : '$m:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final vc = _vc;
    if (_ready && vc != null) {
      return Container(
        color: Colors.black,
        child: ValueListenableBuilder<VideoPlayerValue>(
          valueListenable: vc,
          builder: (context, value, _) {
            final duration = value.duration;
            final position = value.position > duration ? duration : value.position;
            final maxMs =
                duration.inMilliseconds <= 0 ? 1.0 : duration.inMilliseconds.toDouble();
            final posMs = position.inMilliseconds.toDouble().clamp(0.0, maxMs);

            return Stack(
              fit: StackFit.expand,
              children: [
                GestureDetector(
                  onTap: _onVideoTap,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Center(
                        child: SizedBox.expand(
                          child: FittedBox(
                            fit: _fill ? BoxFit.cover : BoxFit.contain,
                            child: SizedBox(
                              width: value.size.width <= 0 ? 1280 : value.size.width,
                              height: value.size.height <= 0 ? 720 : value.size.height,
                              child: VideoPlayer(vc),
                            ),
                          ),
                        ),
                      ),
                      if (value.isBuffering)
                        const SizedBox(
                          width: 26,
                          height: 26,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white),
                        ),
                      if (!value.isPlaying && !value.isBuffering)
                        Container(
                          width: 56,
                          height: 56,
                          decoration: BoxDecoration(
                            color: ZavColors.accent,
                            border: Border.all(color: Colors.white, width: 2),
                          ),
                          child: Icon(
                            position >= duration && duration > Duration.zero
                                ? Icons.replay
                                : Icons.play_arrow,
                            size: 32,
                            color: Colors.white,
                          ),
                        ),
                    ],
                  ),
                ),
                // Overlay, not a column row: fading it out must not resize the
                // video. Hidden controls also stop swallowing taps.
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: AnimatedOpacity(
                    opacity: _controls ? 1 : 0,
                    duration: const Duration(milliseconds: 160),
                    curve: Curves.easeOut,
                    child: IgnorePointer(
                      ignoring: !_controls,
                      child: Container(
                        color: Colors.black.withValues(alpha: 0.85),
                        padding: const EdgeInsets.fromLTRB(6, 2, 6, 6),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // Seek bar — drag to scrub, tap to jump.
                            SliderTheme(
                              data: SliderTheme.of(context).copyWith(
                                trackHeight: 3,
                                thumbShape: const RoundSliderThumbShape(
                                    enabledThumbRadius: 6),
                                overlayShape:
                                    const RoundSliderOverlayShape(overlayRadius: 12),
                                activeTrackColor: ZavColors.accent,
                                inactiveTrackColor: Colors.white24,
                                thumbColor: Colors.white,
                                overlayColor:
                                    ZavColors.accent.withValues(alpha: 0.2),
                              ),
                              child: Slider(
                                value: posMs,
                                max: maxMs,
                                onChangeStart: (_) {
                                  _hideTimer?.cancel();
                                  setState(() => _dragging = true);
                                },
                                onChanged: (v) async {
                                  if (!_dragging) setState(() => _dragging = true);
                                  await vc.seekTo(
                                      Duration(milliseconds: v.round()));
                                },
                                onChangeEnd: (_) {
                                  setState(() => _dragging = false);
                                  _armHide();
                                },
                              ),
                            ),
                            Row(
                              children: [
                                _ctrl(
                                  value.isPlaying ? Icons.pause : Icons.play_arrow,
                                  _togglePlay,
                                  tooltip: value.isPlaying ? 'Pause' : 'Play',
                                ),
                                _ctrl(
                                    Icons.replay_10,
                                    () => _skip(const Duration(seconds: -10)),
                                    tooltip: 'Mundur 10 detik'),
                                _ctrl(
                                    Icons.forward_10,
                                    () => _skip(const Duration(seconds: 10)),
                                    tooltip: 'Maju 10 detik'),
                                Padding(
                                  padding:
                                      const EdgeInsets.symmetric(horizontal: 4),
                                  child: Text(
                                    '${_time(position)} / ${_time(duration)}',
                                    style: const TextStyle(
                                        fontFamily: 'DMMono',
                                        fontSize: 9.5,
                                        color: Colors.white),
                                  ),
                                ),
                                const Spacer(),
                                _ctrl(
                                  _muted || _volume == 0
                                      ? Icons.volume_off
                                      : (_volume < 0.5
                                          ? Icons.volume_down
                                          : Icons.volume_up),
                                  _toggleMute,
                                  tooltip: _muted ? 'Nyalakan suara' : 'Bisukan',
                                ),
                                SizedBox(
                                  width: 74,
                                  child: SliderTheme(
                                    data: SliderTheme.of(context).copyWith(
                                      trackHeight: 2,
                                      thumbShape: const RoundSliderThumbShape(
                                          enabledThumbRadius: 4),
                                      overlayShape: const RoundSliderOverlayShape(
                                          overlayRadius: 8),
                                      activeTrackColor: Colors.white,
                                      inactiveTrackColor: Colors.white24,
                                      thumbColor: ZavColors.accent,
                                    ),
                                    child: Slider(
                                      value: _muted ? 0 : _volume,
                                      onChanged: (v) {
                                        _showControls();
                                        _setVolume(v);
                                      },
                                    ),
                                  ),
                                ),
                                _ctrl(Icons.crop_free, () {
                                  _showControls();
                                  setState(() => _fill = !_fill);
                                }, tooltip: 'Isi layar / pas layar'),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      );
    }
    return GestureDetector(
      onTap: _failed ? null : _init,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (widget.poster != null && widget.poster!.isNotEmpty)
            Image.network(
              widget.poster!,
              headers: imageHeaders(),
              fit: BoxFit.cover,
              cacheWidth: 1080,
              errorBuilder: (_, e, s) => Container(color: Colors.black12),
            )
          else
            Container(color: Colors.black12),
          Container(color: Colors.black.withValues(alpha: 0.28)),
          Center(
            child: _failed
                ? const Text('Preview tidak tersedia',
                    style: TextStyle(
                        fontFamily: 'DMMono', fontSize: 11, color: Colors.white))
                : Container(
                    width: 60,
                    height: 60,
                    decoration: BoxDecoration(
                      color: ZavColors.accent,
                      border: Border.all(color: Colors.white, width: 2),
                    ),
                    child: const Icon(Icons.play_arrow,
                        size: 34, color: Colors.white),
                  ),
          ),
        ],
      ),
    );
  }
}
