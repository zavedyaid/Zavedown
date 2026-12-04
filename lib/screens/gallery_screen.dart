import 'dart:io';

import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/theme.dart';
import '../core/ui.dart';
import '../models/media.dart';
import '../services/history_store.dart';
import '../services/http_client.dart';

/// Filter cepat di galeri.
enum _GalleryFilter { all, video, photo, audio, favorite }

/// Urutan tampil.
enum _GallerySort { newest, largest, name }

/// The download gallery — every saved file, newest first, as a grid of
/// thumbnails. Tap a tile for open / share / delete / jump-to-source;
/// long-press to select several at once.
class GalleryScreen extends StatefulWidget {
  const GalleryScreen({super.key, required this.history});
  final HistoryStore history;

  @override
  State<GalleryScreen> createState() => _GalleryScreenState();
}

class _GalleryScreenState extends State<GalleryScreen> {
  final _search = TextEditingController();
  _GalleryFilter _filter = _GalleryFilter.all;
  _GallerySort _sort = _GallerySort.newest;
  final Set<String> _selected = {};
  bool _selecting = false;

  HistoryStore get history => widget.history;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<HistoryRecord> _visible(List<HistoryRecord> all) {
    final q = _search.text.trim().toLowerCase();
    var list = all.where((r) {
      switch (_filter) {
        case _GalleryFilter.video:
          if (!r.isVideo) return false;
        case _GalleryFilter.photo:
          if (!r.isImage) return false;
        case _GalleryFilter.audio:
          if (!r.isAudio) return false;
        case _GalleryFilter.favorite:
          if (!r.favorite) return false;
        case _GalleryFilter.all:
          break;
      }
      return q.isEmpty || r.haystack.contains(q);
    }).toList();
    // Satu comparator: favorit dulu (kecuali urut nama), lalu kunci utama,
    // lalu path sebagai tie-break. Dua `sort` berturut-turut tidak boleh —
    // List.sort tidak stabil, jadi urutan baris kedua bisa merusak yang pertama.
    int primary(HistoryRecord a, HistoryRecord b) => switch (_sort) {
          _GallerySort.newest => b.savedAt.compareTo(a.savedAt),
          _GallerySort.largest => b.bytes.compareTo(a.bytes),
          _GallerySort.name => a.title
              .toLowerCase()
              .compareTo(b.title.toLowerCase()),
        };
    list.sort((a, b) {
      if (_sort != _GallerySort.name && a.favorite != b.favorite) {
        return a.favorite ? -1 : 1;
      }
      final byPrimary = primary(a, b);
      return byPrimary != 0 ? byPrimary : a.path.compareTo(b.path);
    });
    return list;
  }

  void _toggleSelect(String path) {
    setState(() {
      if (!_selected.remove(path)) _selected.add(path);
      if (_selected.isEmpty) _selecting = false;
    });
  }

  Future<void> _deleteSelected() async {
    final paths = _selected.toList();
    for (final path in paths) {
      try {
        final file = File(path);
        if (await file.exists()) await file.delete();
      } catch (_) {}
      await history.remove(path);
    }
    if (!mounted) return;
    setState(() {
      _selected.clear();
      _selecting = false;
    });
  }

  Future<void> _shareSelected() async {
    final files = _selected
        .map((p) => File(p))
        .where((f) => f.existsSync())
        .map((f) => XFile(f.path))
        .toList();
    if (files.isEmpty) return;
    await Share.shareXFiles(files);
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      body: DotBackground(
        child: SafeArea(
          child: Column(
            children: [
              NeoHeader(
                title: _selecting ? '${_selected.length} DIPILIH' : 'Galeri',
                actions: [
                  if (_selecting) ...[
                    IconSquare(
                        icon: Icons.share,
                        onTap: _selected.isEmpty ? null : _shareSelected),
                    IconSquare(
                        icon: Icons.delete_outline,
                        onTap: _selected.isEmpty ? null : _deleteSelected),
                    IconSquare(
                        icon: Icons.close,
                        onTap: () => setState(() {
                              _selected.clear();
                              _selecting = false;
                            })),
                  ] else
                    IconSquare(
                        icon: Icons.close,
                        onTap: () => Navigator.of(context).pop()),
                ],
              ),
              Expanded(
                child: ListenableBuilder(
                  listenable: history,
                  builder: (context, _) {
                    final all = history.records;
                    if (all.isEmpty) return _empty(dark);
                    final records = _visible(all);
                    final (files, bytes) = history.totals;
                    return ListView(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
                      children: [
                        Row(
                          children: [
                            Text('${records.length}/${files} FILE',
                                style: TextStyle(
                                    fontFamily: 'Anton',
                                    fontSize: 16,
                                    letterSpacing: 0.5,
                                    color: dark ? ZavColors.darkInk : ZavColors.ink)),
                            const Spacer(),
                            Text(formatBytes(bytes),
                                style: TextStyle(
                                    fontFamily: 'DMMono',
                                    fontSize: 10,
                                    color: dark
                                        ? const Color(0xFFB4B4B8)
                                        : ZavColors.mutedFg)),
                          ],
                        ),
                        const SizedBox(height: 10),
                        _searchBox(dark),
                        const SizedBox(height: 10),
                        _chips(dark),
                        const SizedBox(height: 10),
                        _sortRow(dark),
                        const SizedBox(height: 14),
                        if (records.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 40),
                            child: Center(
                              child: Text('Tidak ada file yang cocok',
                                  style: TextStyle(
                                      fontFamily: 'DMMono',
                                      fontSize: 11,
                                      color: dark
                                          ? const Color(0xFFB4B4B8)
                                          : ZavColors.mutedFg)),
                            ),
                          )
                        else
                          GridView.builder(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            gridDelegate:
                                const SliverGridDelegateWithFixedCrossAxisCount(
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

  Widget _searchBox(bool dark) => NeoCard(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: Row(
          children: [
            Icon(Icons.search,
                size: 18,
                color: dark ? const Color(0xFFB4B4B8) : ZavColors.mutedFg),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _search,
                onChanged: (_) => setState(() {}),
                style: const TextStyle(fontFamily: 'DMMono', fontSize: 12),
                decoration: const InputDecoration(
                  isDense: true,
                  border: InputBorder.none,
                  hintText: 'Cari judul, author, caption…',
                ),
              ),
            ),
            if (_search.text.isNotEmpty)
              GestureDetector(
                onTap: () => setState(() => _search.clear()),
                child: const Icon(Icons.close, size: 16),
              ),
          ],
        ),
      );

  Widget _chips(bool dark) {
    final items = [
      (_GalleryFilter.all, 'Semua'),
      (_GalleryFilter.video, 'Video'),
      (_GalleryFilter.photo, 'Foto'),
      (_GalleryFilter.audio, 'Audio'),
      (_GalleryFilter.favorite, 'Favorit'),
    ];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final (value, label) in items) ...[
            GestureDetector(
              onTap: () => setState(() => _filter = value),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: _filter == value ? ZavColors.accent : Colors.transparent,
                  border: Border.all(
                      color: dark ? ZavColors.darkInk : ZavColors.ink, width: 2),
                ),
                child: Text(label,
                    style: TextStyle(
                        fontFamily: 'DMMono',
                        fontSize: 10,
                        fontWeight: FontWeight.w500,
                        color: _filter == value ? Colors.white : null)),
              ),
            ),
            const SizedBox(width: 6),
          ],
        ],
      ),
    );
  }

  Widget _sortRow(bool dark) {
    final label = switch (_sort) {
      _GallerySort.newest => 'Terbaru',
      _GallerySort.largest => 'Terbesar',
      _GallerySort.name => 'Nama A-Z',
    };
    return Row(
      children: [
        Text('URUT: ${label.toUpperCase()}',
            style: TextStyle(
                fontFamily: 'DMMono',
                fontSize: 9.5,
                color: dark ? const Color(0xFFB4B4B8) : ZavColors.mutedFg)),
        const Spacer(),
        GestureDetector(
          onTap: () => setState(() {
            _sort = _GallerySort
                .values[(_sort.index + 1) % _GallerySort.values.length];
          }),
          child: const Text('GANTI',
              style: TextStyle(
                  fontFamily: 'DMMono',
                  fontSize: 10,
                  fontWeight: FontWeight.w500,
                  color: ZavColors.accent)),
        ),
      ],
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
    final selected = _selected.contains(record.path);
    return GestureDetector(
      onLongPress: () {
        setState(() {
          _selecting = true;
          _toggleSelect(record.path);
        });
      },
      child: NeoCard(
        padding: const EdgeInsets.all(0),
        offset: ZavTheme.shadowBtn,
        borderColor: selected ? ZavColors.accent : null,
        onTap: () => _selecting ? _toggleSelect(record.path) : _open(context, record),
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
                  if (selected)
                    const Positioned.fill(
                      child: ColoredBox(color: Color(0x55000000)),
                    ),
                  Positioned(
                    top: 6,
                    right: 6,
                    child: GestureDetector(
                      onTap: () => history.toggleFavorite(record.path),
                      child: Container(
                        padding: const EdgeInsets.all(3),
                        color: ZavColors.ink.withValues(alpha: 0.55),
                        child: Icon(
                          record.favorite ? Icons.star : Icons.star_border,
                          size: 16,
                          color: record.favorite
                              ? const Color(0xFFFFC53D)
                              : Colors.white,
                        ),
                      ),
                    ),
                  ),
                  if (!exists)
                    const Positioned(
                      bottom: 6,
                      left: 6,
                      child: Icon(Icons.error_outline,
                          size: 14, color: ZavColors.warn),
                    ),
                  if (_selecting)
                    Positioned(
                      bottom: 6,
                      right: 6,
                      child: Container(
                        width: 20,
                        height: 20,
                        color: selected ? ZavColors.accent : Colors.white,
                        child: Icon(
                          selected ? Icons.check : Icons.crop_square,
                          size: 14,
                          color: selected ? Colors.white : ZavColors.ink,
                        ),
                      ),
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
                  Text(
                      [
                        record.sizeLabel,
                        record.platform,
                        if (record.author != null) record.author!,
                      ].join(' · '),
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
              if (record.caption != null && record.caption != record.title) ...[
                const SizedBox(height: 8),
                Text(record.caption!,
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontFamily: 'DMMono', fontSize: 10, height: 1.5)),
              ],
              if (record.sourceUrl != null) ...[
                const SizedBox(height: 8),
                GestureDetector(
                  onTap: () => launchUrl(Uri.parse(record.sourceUrl!), mode: LaunchMode.externalApplication),
                  child: const Text('Buka postingan asli',
                      style: TextStyle(
                          fontFamily: 'DMMono',
                          fontSize: 10,
                          color: ZavColors.accent)),
                ),
              ],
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
                  if (record.sourceUrl != null)
                    NeoButton(
                      label: 'Sumber',
                      icon: Icons.link,
                      onTap: () => launchUrl(Uri.parse(record.sourceUrl!), mode: LaunchMode.externalApplication),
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
                    label: record.favorite ? 'Favorit ✓' : 'Favorit',
                    icon: Icons.star_border,
                    onTap: () {
                      Navigator.of(context).pop();
                      history.toggleFavorite(record.path);
                    },
                  ),
                  NeoButton(
                    label: 'Pilih',
                    icon: Icons.checklist,
                    onTap: () {
                      Navigator.of(context).pop();
                      setState(() {
                        _selecting = true;
                        _toggleSelect(record.path);
                      });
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
}
