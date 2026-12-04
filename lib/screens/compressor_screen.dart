import 'dart:io';

import 'package:flutter/material.dart';

import '../core/anim.dart';
import '../core/theme.dart';
import '../core/ui.dart';
import '../models/media.dart';
import '../services/history_store.dart';
import '../services/image_ops.dart';
import '../widgets/gallery_picker.dart';

/// Kompres foto galeri: pilih beberapa, atur kualitas & sisi terpanjang,
/// hasilnya disimpan sebagai file baru (aslinya tidak disentuh).
class CompressorScreen extends StatefulWidget {
  const CompressorScreen({super.key, required this.history});
  final HistoryStore history;

  @override
  State<CompressorScreen> createState() => _CompressorScreenState();
}

class _CompressorScreenState extends State<CompressorScreen> {
  final List<String> _selected = [];
  int _quality = 80;
  int _maxSide = 1920;
  bool _busy = false;
  String _status = '';
  final List<ProcessedImage> _done = [];

  List<HistoryRecord> get _photos => widget.history.records
      .where((r) => r.isImage && File(r.path).existsSync())
      .toList();

  Future<void> _run() async {
    if (_busy || _selected.isEmpty) return;
    setState(() {
      _busy = true;
      _done.clear();
      _status = 'Memproses 0/${_selected.length}…';
    });
    var saved = 0;
    for (var i = 0; i < _selected.length; i++) {
      if (!mounted) return;
      setState(() => _status = 'Memproses ${i + 1}/${_selected.length}…');
      try {
        final out = await ImageOps.compress(File(_selected[i]),
            maxSide: _maxSide, quality: _quality);
        saved += out.savedBytes;
        await widget.history.add(HistoryRecord(
          title: '${_titleOf(_selected[i])} (kompres)',
          platform: 'alat',
          path: out.file.path,
          ext: 'jpg',
          bytes: out.afterBytes,
          savedAt: DateTime.now(),
          quality: 'kompres $_quality%',
        ));
        if (mounted) setState(() => _done.add(out));
      } catch (e) {
        if (mounted) zavToast(context, 'Gagal: $e');
      }
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _status = '';
      _selected.clear();
    });
    zavToast(context,
        '${_done.length} foto dikompres · hemat ${formatBytes(saved)}');
  }

  String _titleOf(String path) {
    final name = path.split('/').last;
    final dot = name.lastIndexOf('.');
    return dot > 0 ? name.substring(0, dot) : name;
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
                title: 'Kompres Gambar',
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
                      'Pilih foto, atur kualitas, lalu simpan salinan yang lebih '
                      'kecil. File asli tetap ada.',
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
                    _label('KUALITAS', line),
                    _chips([60, 75, 80, 85, 92], _quality,
                        (v) => setState(() => _quality = v)),
                    const SizedBox(height: 14),
                    _label('SISI TERPANJANG', line),
                    _chips([720, 1080, 1920, 2560], _maxSide,
                        (v) => setState(() => _maxSide = v)),
                    const SizedBox(height: 18),
                    NeoButton(
                      label: 'Kompres ${_selected.length} foto',
                      icon: Icons.photo_size_select_large,
                      expand: true,
                      filled: true,
                      busy: _busy,
                      onTap: _selected.isEmpty || _busy ? null : _run,
                    ),
                    if (_status.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      ZavLoader(label: _status),
                    ],
                    if (_done.isNotEmpty) ...[
                      const SizedBox(height: 18),
                      _label('HASIL', line),
                      for (final out in _done) _resultRow(out),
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

  Widget _label(String text, Color line) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(text,
            style: TextStyle(
                fontFamily: 'DMMono',
                fontSize: 9.5,
                letterSpacing: 0.8,
                color: line)),
      );

  Widget _chips(
          List<int> values, int current, ValueChanged<int> onTap) =>
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final v in values)
            GestureDetector(
              onTap: () => onTap(v),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: current == v ? ZavColors.accent : Colors.transparent,
                  border: Border.all(color: ZavColors.accent, width: 1.5),
                ),
                child: Text(v >= 100 ? '${v}px' : '$v%',
                    style: TextStyle(
                        fontFamily: 'DMMono',
                        fontSize: 10,
                        fontWeight: FontWeight.w500,
                        color: current == v ? Colors.white : ZavColors.accent)),
              ),
            ),
        ],
      );

  Widget _resultRow(ProcessedImage out) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(
          children: [
            const Icon(Icons.check_circle_outline,
                size: 15, color: ZavColors.ok),
            const SizedBox(width: 6),
            Expanded(
              child: Text(out.file.path.split('/').last,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontFamily: 'DMMono', fontSize: 10)),
            ),
            Text(
                '${formatBytes(out.beforeBytes)} → ${formatBytes(out.afterBytes)}'
                ' · ${out.width}×${out.height}',
                style: const TextStyle(
                    fontFamily: 'DMMono',
                    fontSize: 8.5,
                    color: ZavColors.mutedFg)),
          ],
        ),
      );
}
