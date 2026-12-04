import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../core/ui.dart';
import '../services/gallery_ops.dart';
import '../services/history_store.dart';

/// Ganti nama banyak file sekaligus dengan pola: {n}, {n:3}, {name}, {date},
/// {ext}. Ekstensi asli selalu dipertahankan.
class BulkRenameScreen extends StatefulWidget {
  const BulkRenameScreen({super.key, required this.history});
  final HistoryStore history;

  @override
  State<BulkRenameScreen> createState() => _BulkRenameScreenState();
}

class _BulkRenameScreenState extends State<BulkRenameScreen> {
  final _pattern = TextEditingController(text: 'zave-{n:2}-{name}');
  final Set<String> _selected = {};
  bool _busy = false;

  @override
  void dispose() {
    _pattern.dispose();
    super.dispose();
  }

  String _withoutExt(String name) {
    final dot = name.lastIndexOf('.');
    return dot > 0 ? name.substring(0, dot) : name;
  }

  Future<void> _rename() async {
    if (_busy || _selected.isEmpty) return;
    setState(() => _busy = true);
    final records = widget.history.records.where((r) => _selected.contains(r.path)).toList();
    var ok = 0;
    for (var i = 0; i < records.length; i++) {
      final target = renamePreview(_pattern.text, records[i], i + 1);
      final moved = await widget.history.rename(records[i].path, _withoutExt(target));
      if (moved != null) ok++;
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _selected.clear();
    });
    zavToast(context, '$ok file diganti namanya');
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final line = dark ? ZavColors.darkInk : ZavColors.ink;
    final muted = dark ? const Color(0xFFB4B4B8) : ZavColors.mutedFg;
    return Scaffold(
      body: DotBackground(
        child: SafeArea(
          child: Column(
            children: [
              NeoHeader(
                title: 'Ganti Nama Massal',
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
                    final records = widget.history.records;
                    final previewRecords = _selected.isEmpty
                        ? records.take(3).toList()
                        : records
                            .where((r) => _selected.contains(r.path))
                            .take(3)
                            .toList();
                    return ListView(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
                      children: [
                        TextField(
                          controller: _pattern,
                          style: const TextStyle(
                              fontFamily: 'DMMono', fontSize: 12),
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(
                            labelText: 'Pola nama',
                            helperText: 'Token: {n} {n:3} {name} {date} {ext}',
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text('PRATINJAU',
                            style: TextStyle(
                                fontFamily: 'DMMono',
                                fontSize: 9.5,
                                letterSpacing: 0.8,
                                color: line)),
                        const SizedBox(height: 6),
                        for (var i = 0; i < previewRecords.length; i++)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Text(
                              '${previewRecords[i].fileName}  →  '
                              '${renamePreview(_pattern.text, previewRecords[i], i + 1)}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontFamily: 'DMMono',
                                  fontSize: 9.5,
                                  color: muted),
                            ),
                          ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Text('PILIH FILE (${_selected.length}/${records.length})',
                                style: TextStyle(
                                    fontFamily: 'DMMono',
                                    fontSize: 9.5,
                                    color: line)),
                            const Spacer(),
                            GestureDetector(
                              onTap: () => setState(() {
                                if (_selected.length == records.length) {
                                  _selected.clear();
                                } else {
                                  _selected.addAll(records.map((r) => r.path));
                                }
                              }),
                              child: const Text('PILIH SEMUA',
                                  style: TextStyle(
                                      fontFamily: 'DMMono',
                                      fontSize: 9.5,
                                      color: ZavColors.accent)),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        for (final r in records)
                          GestureDetector(
                            onTap: () => setState(() {
                              if (!_selected.remove(r.path)) {
                                _selected.add(r.path);
                              }
                            }),
                            behavior: HitTestBehavior.opaque,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 7),
                              child: Row(
                                children: [
                                  Icon(
                                    _selected.contains(r.path)
                                        ? Icons.check_box
                                        : Icons.check_box_outline_blank,
                                    size: 18,
                                    color: _selected.contains(r.path)
                                        ? ZavColors.accent
                                        : muted,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(r.fileName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontSize: 11)),
                                  ),
                                  Text(r.sizeLabel,
                                      style: TextStyle(
                                          fontFamily: 'DMMono',
                                          fontSize: 9,
                                          color: muted)),
                                ],
                              ),
                            ),
                          ),
                        const SizedBox(height: 12),
                        NeoButton(
                          label: 'Ganti nama ${_selected.length} file',
                          icon: Icons.drive_file_rename_outline,
                          expand: true,
                          filled: true,
                          busy: _busy,
                          onTap: _selected.isEmpty || _busy ? null : _rename,
                        ),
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
}
