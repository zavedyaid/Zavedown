import 'dart:io';

import 'package:flutter/material.dart';

import '../core/anim.dart';
import '../core/theme.dart';
import '../core/ui.dart';
import '../models/media.dart';
import '../services/history_store.dart';
import '../services/image_ops.dart';
import '../widgets/gallery_picker.dart';

/// Konversi JPG <-> PNG dari galeri. PNG untuk transparansi/kualitas,
/// JPG untuk ukuran kecil.
class ConverterScreen extends StatefulWidget {
  const ConverterScreen({super.key, required this.history});
  final HistoryStore history;

  @override
  State<ConverterScreen> createState() => _ConverterScreenState();
}

class _ConverterScreenState extends State<ConverterScreen> {
  final List<String> _selected = [];
  String _format = 'png';
  bool _busy = false;
  String _status = '';
  int _converted = 0;
  int _bytesBefore = 0;
  int _bytesAfter = 0;

  List<HistoryRecord> get _photos => widget.history.records
      .where((r) => r.isImage && File(r.path).existsSync())
      .toList();

  Future<void> _run() async {
    if (_busy || _selected.isEmpty) return;
    setState(() {
      _busy = true;
      _converted = 0;
      _bytesBefore = 0;
      _bytesAfter = 0;
      _status = 'Mengonversi 0/${_selected.length}…';
    });
    for (var i = 0; i < _selected.length; i++) {
      if (!mounted) return;
      setState(() => _status = 'Mengonversi ${i + 1}/${_selected.length}…');
      try {
        final out = await ImageOps.convert(File(_selected[i]), format: _format);
        _converted++;
        _bytesBefore += out.beforeBytes;
        _bytesAfter += out.afterBytes;
        final name = _selected[i].split('/').last;
        final dot = name.lastIndexOf('.');
        await widget.history.add(HistoryRecord(
          title: '${dot > 0 ? name.substring(0, dot) : name} '
              '(${_format.toUpperCase()})',
          platform: 'alat',
          path: out.file.path,
          ext: _format,
          bytes: out.afterBytes,
          savedAt: DateTime.now(),
          quality: 'konversi ${_format.toUpperCase()}',
        ));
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
        '$_converted foto jadi ${_format.toUpperCase()} · '
        '${formatBytes(_bytesBefore)} → ${formatBytes(_bytesAfter)}');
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
                title: 'Konversi Gambar',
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
                      'Ubah format foto yang sudah ada di galeri. Hasilnya '
                      'file baru, yang lama tidak dihapus.',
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
                    Text('FORMAT TUJUAN',
                        style: TextStyle(
                            fontFamily: 'DMMono',
                            fontSize: 9.5,
                            letterSpacing: 0.8,
                            color: line)),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        for (final f in const ['png', 'jpg']) ...[
                          Expanded(
                            child: GestureDetector(
                              onTap: () => setState(() => _format = f),
                              child: Container(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 10),
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: _format == f
                                      ? ZavColors.accent
                                      : Colors.transparent,
                                  border: Border.all(
                                      color: ZavColors.accent, width: 1.5),
                                ),
                                child: Text(f.toUpperCase(),
                                    style: TextStyle(
                                        fontFamily: 'DMMono',
                                        fontSize: 11,
                                        fontWeight: FontWeight.w500,
                                        color: _format == f
                                            ? Colors.white
                                            : ZavColors.accent)),
                              ),
                            ),
                          ),
                          if (f != 'jpg') const SizedBox(width: 8),
                        ],
                      ],
                    ),
                    const SizedBox(height: 18),
                    NeoButton(
                      label: 'Konversi ${_selected.length} foto',
                      icon: Icons.swap_horiz,
                      expand: true,
                      filled: true,
                      busy: _busy,
                      onTap: _selected.isEmpty || _busy ? null : _run,
                    ),
                    if (_status.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      ZavLoader(label: _status),
                    ],
                    if (!_busy && _converted > 0) ...[
                      const SizedBox(height: 14),
                      NeoCard(
                        child: Text(
                          '$_converted file tersimpan di galeri '
                          '(${formatBytes(_bytesAfter)} total).',
                          style: const TextStyle(
                              fontFamily: 'DMMono', fontSize: 10.5, height: 1.5),
                        ),
                      ),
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
