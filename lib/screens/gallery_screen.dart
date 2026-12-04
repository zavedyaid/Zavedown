import 'dart:io';

import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:share_plus/share_plus.dart';

import '../core/theme.dart';
import '../core/ui.dart';
import '../services/history_store.dart';
import '../services/http_client.dart';

/// The download gallery — every saved file, newest first, as a grid of
/// thumbnails. Tap a tile for open / share / delete / jump-to-source.
class GalleryScreen extends StatelessWidget {
  const GalleryScreen({super.key, required this.history});
  final HistoryStore history;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      body: DotBackground(
        child: SafeArea(
          child: Column(
            children: [
              NeoHeader(
                title: 'Galeri',
                actions: [
                  IconSquare(icon: Icons.close, onTap: () => Navigator.of(context).pop()),
                ],
              ),
              Expanded(
                child: ListenableBuilder(
                  listenable: history,
                  builder: (context, _) {
                    final records = history.records;
                    if (records.isEmpty) return _empty(dark);
                    return ListView(
                      padding: const EdgeInsets.fromLTRB(16, 20, 16, 40),
                      children: [
                        Row(
                          children: [
                            Text('${records.length} FILE',
                                style: TextStyle(
                                    fontFamily: 'Anton',
                                    fontSize: 16,
                                    letterSpacing: 0.5,
                                    color: dark ? ZavColors.darkInk : ZavColors.ink)),
                            const Spacer(),
                            GestureDetector(
                              onTap: () => _confirmClear(context),
                              child: const Text('HAPUS SEMUA',
                                  style: TextStyle(
                                      fontFamily: 'DMMono',
                                      fontSize: 11,
                                      color: ZavColors.accent,
                                      fontWeight: FontWeight.w500)),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        GridView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 2,
                            crossAxisSpacing: 12,
                            mainAxisSpacing: 12,
                            childAspectRatio: 0.82,
                          ),
                          itemCount: records.length,
                          itemBuilder: (context, i) => _tile(context, records[i]),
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

  Widget _empty(bool dark) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.photo_library_outlined, size: 42, color: ZavColors.accent),
            const SizedBox(height: 12),
            Text('Galeri masih kosong',
                style: TextStyle(
                    fontFamily: 'DMMono',
                    fontSize: 12,
                    color: dark ? const Color(0xFFB4B4B8) : ZavColors.mutedFg)),
          ],
        ),
      );

  Widget _tile(BuildContext context, HistoryRecord record) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final exists = File(record.path).existsSync();
    return NeoCard(
      padding: const EdgeInsets.all(0),
      offset: ZavTheme.shadowBtn,
      onTap: () => _open(context, record),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                _thumb(record, dark),
                Positioned(
                  top: 6,
                  left: 6,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    color: ZavColors.ink,
                    child: Text(record.ext.toUpperCase(),
                        style: const TextStyle(
                            fontFamily: 'DMMono',
                            fontSize: 9,
                            fontWeight: FontWeight.w500,
                            color: Colors.white)),
                  ),
                ),
                if (!exists)
                  const Positioned(
                    top: 6,
                    right: 6,
                    child: Icon(Icons.error_outline, size: 14, color: ZavColors.warn),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(record.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text('${record.sizeLabel} · ${record.platform}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontFamily: 'DMMono',
                        fontSize: 9.5,
                        color: dark ? const Color(0xFFB4B4B8) : ZavColors.mutedFg)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _thumb(HistoryRecord record, bool dark) {
    final fallback = Container(
      color: dark ? ZavColors.darkMuted : ZavColors.muted,
      child: Center(
        child: Icon(
          record.isAudio
              ? Icons.music_note
              : record.isImage
                  ? Icons.image_outlined
                  : Icons.movie_creation_outlined,
          size: 30,
          color: ZavColors.accent,
        ),
      ),
    );
    if (record.isImage && File(record.path).existsSync()) {
      return Image.file(File(record.path), fit: BoxFit.cover,
          errorBuilder: (_, e, s) => fallback);
    }
    if (record.thumbnail != null && record.thumbnail!.isNotEmpty) {
      return Image.network(record.thumbnail!,
          headers: imageHeaders(),
          fit: BoxFit.cover,
          // Grid tiles are ~110 dp: decoding the full screenshot here is a
          // guaranteed jank source while scrolling.
          cacheWidth: 330,
          filterQuality: FilterQuality.low,
          errorBuilder: (_, e, s) => fallback);
    }
    return fallback;
  }

  void _open(BuildContext context, HistoryRecord record) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Theme.of(context).brightness == Brightness.dark
          ? ZavColors.darkCard
          : ZavColors.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(record.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text('${record.fileName} · ${record.sizeLabel}',
                  style: const TextStyle(fontFamily: 'DMMono', fontSize: 10.5)),
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  NeoButton(
                    label: 'Buka',
                    icon: Icons.open_in_new,
                    filled: true,
                    onTap: () {
                      Navigator.of(context).pop();
                      OpenFilex.open(record.path);
                    },
                  ),
                  NeoButton(
                    label: 'Bagikan',
                    icon: Icons.share,
                    onTap: () => Share.shareXFiles([XFile(record.path)]),
                  ),
                  NeoButton(
                    label: 'Folder',
                    icon: Icons.folder,
                    onTap: () {
                      Navigator.of(context).pop();
                      OpenFilex.open(Directory(record.path).parent.path);
                    },
                  ),
                  NeoButton(
                    label: 'Hapus',
                    icon: Icons.delete_outline,
                    onTap: () async {
                      Navigator.of(context).pop();
                      await _delete(context, record);
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _delete(BuildContext context, HistoryRecord record) async {
    try {
      final file = File(record.path);
      if (await file.exists()) await file.delete();
    } catch (_) {}
    await history.remove(record.path);
  }

  Future<void> _confirmClear(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: Theme.of(context).brightness == Brightness.dark
            ? ZavColors.darkCard
            : ZavColors.card,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.zero,
          side: BorderSide(color: ZavColors.ink, width: 2),
        ),
        title: const Text('Hapus semua file?',
            style: TextStyle(fontFamily: 'Anton', letterSpacing: 0.5)),
        content: const Text(
            'Semua file di galeri ikut dihapus dari penyimpanan.',
            style: TextStyle(fontFamily: 'DMMono', fontSize: 12, height: 1.5)),
        actions: [
          NeoButton(label: 'Batal', small: true, onTap: () => Navigator.of(context).pop(false)),
          NeoButton(
              label: 'Hapus',
              filled: true,
              small: true,
              onTap: () => Navigator.of(context).pop(true)),
        ],
      ),
    );
    if (ok != true) return;
    for (final record in history.records) {
      try {
        final file = File(record.path);
        if (await file.exists()) await file.delete();
      } catch (_) {}
    }
    await history.clear();
  }
}
