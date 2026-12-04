import 'dart:io';

import 'package:flutter/material.dart';

import '../core/anim.dart';
import '../core/theme.dart';
import '../core/ui.dart';
import '../models/media.dart';
import '../services/history_store.dart';
import '../services/slideshow.dart';
import '../widgets/gallery_picker.dart';

/// Slide Studio: foto galeri -> video MP4 (H.264, MediaCodec di HP).
/// Encoder yang sama dengan "Jadikan video" di layar hasil, tapi tanpa perlu
/// link postingan.
class SlideStudioScreen extends StatefulWidget {
  const SlideStudioScreen({super.key, required this.history});
  final HistoryStore history;

  @override
  State<SlideStudioScreen> createState() => _SlideStudioScreenState();
}

class _SlideStudioScreenState extends State<SlideStudioScreen> {
  final List<String> _selected = [];
  int _seconds = 2;
  bool _busy = false;
  String _status = '';

  List<HistoryRecord> get _photos => widget.history.records
      .where((r) => r.isImage && File(r.path).existsSync())
      .toList();

  Future<void> _render() async {
    if (_busy || _selected.isEmpty) return;
    setState(() {
      _busy = true;
      _status = 'Menyiapkan ${_selected.length} foto…';
    });
    try {
      final files = _selected.map(File.new).toList();
      final result = MediaResult(
        platform: 'alat',
        title: 'Slide Studio ${DateTime.now().millisecondsSinceEpoch}',
        downloads: const [],
      );
      final out = await SlideBundle()
          .renderVideo(result, files, secondsPerSlide: _seconds);
      await widget.history.add(HistoryRecord(
        title: 'Slide ${_selected.length} foto · ${_seconds}s',
        platform: 'alat',
        path: out.path,
        ext: 'mp4',
        bytes: await out.length(),
        savedAt: DateTime.now(),
        quality: 'slides-video',
      ));
      if (!mounted) return;
      zavToast(context, 'Video tersimpan: ${out.path.split('/').last}');
      setState(() => _selected.clear());
    } catch (e) {
      if (mounted) zavToast(context, 'Gagal: $e');
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _status = '';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final line = dark ? ZavColors.darkInk : ZavColors.ink;
    return Scaffold(
      body: DotBackground(
        child: SafeArea(
          child: Column(
            children: [
              NeoHeader(
                title: 'Slide Studio',
                actions: [
                  IconSquare(
                      icon: Icons.close,
                      onTap: () => Navigator.of(context).pop()),
                ],
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
                  children: [
                    Text(
                      'Pilih foto (urutan ketukan = urutan tampil), atur durasi, '
                      'lalu render jadi MP4. Encoder jalan di HP, tanpa upload.',
                      style: TextStyle(
                          fontFamily: 'DMMono',
                          fontSize: 10.5,
                          height: 1.5,
                          color: dark
                              ? const Color(0xFFB4B4B8)
                              : ZavColors.mutedFg),
                    ),
                    const SizedBox(height: 12),
                    GalleryPicker(
                      photos: _photos,
                      selected: _selected,
                      onToggle: (path) => setState(() {
                        if (!_selected.remove(path)) _selected.add(path);
                      }),
                    ),
                    const SizedBox(height: 18),
                    Text('DURASI PER FOTO',
                        style: TextStyle(
                            fontFamily: 'DMMono',
                            fontSize: 9.5,
                            letterSpacing: 0.8,
                            color: line)),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        for (final s in const [1, 2, 3, 5]) ...[
                          Expanded(
                            child: GestureDetector(
                              onTap: () => setState(() => _seconds = s),
                              child: Container(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 10),
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: _seconds == s
                                      ? ZavColors.accent
                                      : Colors.transparent,
                                  border: Border.all(
                                      color: ZavColors.accent, width: 1.5),
                                ),
                                child: Text('${s}s',
                                    style: TextStyle(
                                        fontFamily: 'DMMono',
                                        fontSize: 11,
                                        fontWeight: FontWeight.w500,
                                        color: _seconds == s
                                            ? Colors.white
                                            : ZavColors.accent)),
                              ),
                            ),
                          ),
                          if (s != 5) const SizedBox(width: 8),
                        ],
                      ],
                    ),
                    const SizedBox(height: 18),
                    NeoButton(
                      label: 'Render ${_selected.length} foto',
                      icon: Icons.movie_creation_outlined,
                      expand: true,
                      filled: true,
                      busy: _busy,
                      onTap: _selected.isEmpty || _busy ? null : _render,
                    ),
                    if (_status.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      ZavLoader(label: _status),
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
}
