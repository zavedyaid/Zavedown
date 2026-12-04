import 'dart:io';

import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../core/ui.dart';
import '../models/media.dart';
import '../services/gallery_ops.dart';
import '../services/history_store.dart';

/// Pembersih galeri: file yang sudah tidak ada, salinan ganda, dan file besar.
class GalleryCleanerScreen extends StatefulWidget {
  const GalleryCleanerScreen({super.key, required this.history});
  final HistoryStore history;

  @override
  State<GalleryCleanerScreen> createState() => _GalleryCleanerScreenState();
}

class _GalleryCleanerScreenState extends State<GalleryCleanerScreen> {
  bool _busy = false;

  Future<void> _deleteRecords(List<HistoryRecord> records,
      {bool deleteFiles = true}) async {
    if (records.isEmpty || _busy) return;
    setState(() => _busy = true);
    var bytes = 0;
    for (final r in records) {
      bytes += r.bytes;
      try {
        final file = File(r.path);
        if (deleteFiles && await file.exists()) await file.delete();
      } catch (_) {}
      await widget.history.remove(r.path);
    }
    if (!mounted) return;
    setState(() => _busy = false);
    zavToast(context, '${records.length} file dibersihkan · ${formatBytes(bytes)}');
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
                title: 'Pembersih Galeri',
                actions: [
                  IconSquare(
                      icon: Icons.close,
                      onTap: () => Navigator.of(context).pop()),
                ],
              ),
              Expanded(
                child: ListenableBuilder(
                  listenable: widget.history,
                  builder: (context, _) {
                    final scan = scanGallery(widget.history.records);
                    final duplicateExtras = [
                      for (final g in scan.duplicates) ...g.skip(1),
                    ];
                    return ListView(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
                      children: [
                        NeoCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('${scan.issueCount} masalah',
                                  style: TextStyle(
                                      fontFamily: 'Anton',
                                      fontSize: 17,
                                      letterSpacing: 0.4,
                                      color: line)),
                              const SizedBox(height: 4),
                              Text(
                                'Bisa dibebaskan ±${formatBytes(scan.reclaimableBytes)}',
                                style: const TextStyle(
                                    fontFamily: 'DMMono',
                                    fontSize: 10.5,
                                    color: ZavColors.accent),
                              ),
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  Expanded(
                                    child: NeoButton(
                                      label: 'Hapus duplikat',
                                      small: true,
                                      expand: true,
                                      onTap: duplicateExtras.isEmpty || _busy
                                          ? null
                                          : () => _deleteRecords(duplicateExtras),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: NeoButton(
                                      label: 'Bersihkan record hilang',
                                      small: true,
                                      expand: true,
                                      onTap: scan.missing.isEmpty || _busy
                                          ? null
                                          : () => _deleteRecords(scan.missing,
                                              deleteFiles: false),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 20),
                        _section('FILE HILANG (${scan.missing.length})', line),
                        if (scan.missing.isEmpty)
                          _empty('Semua file masih ada di HP', dark)
                        else
                          for (final r in scan.missing.take(8))
                            _row(r, dark,
                                trailing: Text(formatBytes(r.bytes),
                                    style: const TextStyle(
                                        fontFamily: 'DMMono', fontSize: 9)),
                                onDelete: () =>
                                    _deleteRecords([r], deleteFiles: false)),
                        const SizedBox(height: 20),
                        _section(
                            'DUPLIKAT (${duplicateExtras.length} salinan)', line),
                        if (duplicateExtras.isEmpty)
                          _empty('Tidak ada file kembar', dark)
                        else
                          for (final group in scan.duplicates.take(6)) ...[
                            Padding(
                              padding: const EdgeInsets.only(top: 6, bottom: 3),
                              child: Text(
                                '${group.length}× ${group.first.title}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    fontFamily: 'DMMono',
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w500),
                              ),
                            ),
                            for (final r in group.skip(1))
                              _row(r, dark,
                                  trailing: const Text('salinan',
                                      style: TextStyle(
                                          fontFamily: 'DMMono',
                                          fontSize: 8.5,
                                          color: ZavColors.mutedFg))),
                          ],
                        const SizedBox(height: 20),
                        _section('FILE BESAR (>50 MB)', line),
                        if (scan.large.isEmpty)
                          _empty('Tidak ada file di atas 50 MB', dark)
                        else
                          for (final r in scan.large.take(10))
                            _row(r, dark,
                                trailing: Text(formatBytes(r.bytes),
                                    style: const TextStyle(
                                        fontFamily: 'DMMono', fontSize: 9)),
                                onDelete: () => _deleteRecords([r])),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _section(String text, Color line) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(text,
            style: TextStyle(
                fontFamily: 'DMMono',
                fontSize: 9.5,
                letterSpacing: 0.8,
                color: line)),
      );

  Widget _empty(String text, bool dark) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Text(text,
            style: TextStyle(
                fontFamily: 'DMMono',
                fontSize: 10,
                color: dark ? const Color(0xFFB4B4B8) : ZavColors.mutedFg)),
      );

  Widget _row(HistoryRecord record, bool dark,
      {Widget? trailing, VoidCallback? onDelete}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          const Icon(Icons.insert_drive_file_outlined,
              size: 14, color: ZavColors.accent),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(record.fileName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 10.5)),
                Text(record.platform,
                    style: TextStyle(
                        fontFamily: 'DMMono',
                        fontSize: 8.5,
                        color: dark
                            ? const Color(0xFFB4B4B8)
                            : ZavColors.mutedFg)),
              ],
            ),
          ),
          if (trailing != null) trailing,
          if (onDelete != null)
            GestureDetector(
              onTap: _busy ? null : onDelete,
              child: const Padding(
                padding: EdgeInsets.all(6),
                child: Icon(Icons.delete_outline,
                    size: 17, color: ZavColors.warn),
              ),
            ),
        ],
      ),
    );
  }
}
