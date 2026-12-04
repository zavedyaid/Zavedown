import 'dart:io';

import 'package:flutter/material.dart';

import '../core/anim.dart';
import '../core/theme.dart';
import '../core/ui.dart';
import '../models/media.dart';
import '../services/history_store.dart';
import '../services/image_ops.dart';
import '../widgets/gallery_picker.dart';

/// Bikin GIF animasi dari foto galeri. Urutan ketukan = urutan frame.
class GifScreen extends StatefulWidget {
  const GifScreen({super.key, required this.history});
  final HistoryStore history;

  @override
  State<GifScreen> createState() => _GifScreenState();
}

class _GifScreenState extends State<GifScreen> {
  final List<String> _selected = [];
  int _delay = 200;
  int _maxSide = 480;
  bool _busy = false;
  String _status = '';

  List<HistoryRecord> get _photos => widget.history.records
      .where((r) => r.isImage && File(r.path).existsSync())
      .toList();

  Future<void> _run() async {
    if (_busy || _selected.isEmpty) return;
    setState(() {
      _busy = true;
      _status = 'Membuat GIF…';
    });
    try {
      final out = await ImageOps.gif(
        _selected.map(File.new).toList(),
        delayMs: _delay,
        maxSide: _maxSide,
      );
      await widget.history.add(HistoryRecord(
        title: 'GIF ${_selected.length} foto',
        platform: 'alat',
        path: out.file.path,
        ext: 'gif',
        bytes: out.afterBytes,
        savedAt: DateTime.now(),
        quality: 'gif ${_delay}ms',
      ));
      if (!mounted) return;
      zavToast(context,
          'GIF tersimpan · ${formatBytes(out.afterBytes)} · ${out.width}×${out.height}');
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
                title: 'Bikin GIF',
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
                      'GIF dari foto galeri, maksimal 40 frame. Urutan pilih = '
                      'urutan animasi; hasilnya masuk galeri.',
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
                    Text('JEDA PER FRAME',
                        style: TextStyle(
                            fontFamily: 'DMMono',
                            fontSize: 9.5,
                            letterSpacing: 0.8,
                            color: line)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      children: [
                        for (final ms in const [100, 200, 400, 800])
                          GestureDetector(
                            onTap: () => setState(() => _delay = ms),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(
                                color: _delay == ms
                                    ? ZavColors.accent
                                    : Colors.transparent,
                                border: Border.all(
                                    color: ZavColors.accent, width: 1.5),
                              ),
                              child: Text('${ms}ms',
                                  style: TextStyle(
                                      fontFamily: 'DMMono',
                                      fontSize: 10,
                                      fontWeight: FontWeight.w500,
                                      color: _delay == ms
                                          ? Colors.white
                                          : ZavColors.accent)),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Text('UKURAN SISI',
                        style: TextStyle(
                            fontFamily: 'DMMono',
                            fontSize: 9.5,
                            letterSpacing: 0.8,
                            color: line)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      children: [
                        for (final px in const [320, 480, 720])
                          GestureDetector(
                            onTap: () => setState(() => _maxSide = px),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(
                                color: _maxSide == px
                                    ? ZavColors.accent
                                    : Colors.transparent,
                                border: Border.all(
                                    color: ZavColors.accent, width: 1.5),
                              ),
                              child: Text('${px}px',
                                  style: TextStyle(
                                      fontFamily: 'DMMono',
                                      fontSize: 10,
                                      fontWeight: FontWeight.w500,
                                      color: _maxSide == px
                                          ? Colors.white
                                          : ZavColors.accent)),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    NeoButton(
                      label: 'Bikin GIF (${_selected.length} foto)',
                      icon: Icons.gif_box_outlined,
                      expand: true,
                      filled: true,
                      busy: _busy,
                      onTap: _selected.isEmpty || _busy ? null : _run,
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
