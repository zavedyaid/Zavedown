import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/theme.dart';
import '../core/ui.dart';
import '../models/media.dart';
import '../services/config.dart';
import '../services/download_manager.dart';
import '../services/engine.dart';
import '../services/history_store.dart';
import '../services/link_tools.dart';

/// "Perkakas" — hal-hal kecil yang sering dibutuhkan sebelum/sesudah
/// mengunduh: menarik semua link dari teks panjang, membersihkan tautan dari
/// parameter pelacak, memperkirakan ukuran file, dan melihat isi galeri.
/// Semua jalan di HP, tanpa request tambahan kecuali saat mengantri unduhan.
class ToolsScreen extends StatefulWidget {
  const ToolsScreen({
    super.key,
    required this.config,
    required this.engine,
    required this.manager,
    required this.history,
  });

  final AppConfig config;
  final DownloadEngine engine;
  final DownloadManager manager;
  final HistoryStore history;

  @override
  State<ToolsScreen> createState() => _ToolsScreenState();
}

class _ToolsScreenState extends State<ToolsScreen> {
  final _extract = TextEditingController();
  final _clean = TextEditingController();
  final _duration = TextEditingController(text: '3:00');
  final _bitrate = TextEditingController(text: '4500');
  final _name = TextEditingController(text: 'Video TikTok lucu');
  String _nameExt = 'mp4';

  List<String> _found = const [];
  String _cleaned = '';
  String _cleanPlatform = '';
  String _status = '';
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [_extract, _clean, _duration, _bitrate, _name]) {
      c.dispose();
    }
    super.dispose();
  }

  void _runExtract() {
    final links = extractUrls(_extract.text);
    setState(() {
      _found = links;
      _status = links.isEmpty
          ? 'Tidak ada link http(s) di teks itu'
          : '${links.length} link ditemukan';
    });
  }

  void _runClean() {
    final raw = _clean.text.trim();
    if (raw.isEmpty) return;
    final cleaned = cleanUrl(raw);
    setState(() {
      _cleaned = cleaned;
      _cleanPlatform = platformOf(cleaned);
    });
  }

  Future<void> _queueAll() async {
    if (_busy || _found.isEmpty) return;
    setState(() {
      _busy = true;
      _status = 'Menyelesaikan 0/${_found.length}…';
    });
    var ok = 0;
    var failed = 0;
    for (var i = 0; i < _found.length; i++) {
      if (!mounted) return;
      setState(() => _status = 'Menyelesaikan ${i + 1}/${_found.length}…');
      try {
        final result = await widget.engine.resolve(_found[i]);
        widget.manager.enqueue(result, bestOption(result));
        await widget.config.addHistory(_found[i]);
        ok++;
      } catch (_) {
        failed++;
      }
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _status = [
        '$ok masuk antrian',
        if (failed > 0) '$failed gagal',
      ].join(', ');
    });
    zavToast(context, _status);
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final seconds = parseDuration(_duration.text);
    final kbps = int.tryParse(_bitrate.text.trim()) ?? 0;
    final estimate = estimateBytes(seconds, kbps);

    return Scaffold(
      body: DotBackground(
        child: SafeArea(
          child: Column(
            children: [
              NeoHeader(
                title: 'Perkakas',
                actions: [
                  IconSquare(
                      icon: Icons.close, onTap: () => Navigator.of(context).pop()),
                ],
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 20, 16, 40),
                  children: [
                    _section('EKSTRAK LINK', dark),
                    NeoCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Tempel caption / chat berisi banyak link. Semua '
                            'http(s) diambil sekaligus, duplikat dibuang.',
                            style: TextStyle(
                                fontFamily: 'DMMono', fontSize: 10.5, height: 1.5),
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            controller: _extract,
                            minLines: 3,
                            maxLines: 8,
                            style:
                                const TextStyle(fontFamily: 'DMMono', fontSize: 11.5),
                            decoration: const InputDecoration(
                              hintText: 'https://… https://…',
                            ),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              NeoButton(
                                label: 'Ambil link',
                                icon: Icons.link,
                                small: true,
                                onTap: _runExtract,
                              ),
                              const SizedBox(width: 8),
                              NeoButton(
                                label: 'Antri semua',
                                icon: Icons.download,
                                small: true,
                                filled: true,
                                onTap: _found.isEmpty || _busy ? null : _queueAll,
                              ),
                              const Spacer(),
                              Text('${_found.length}',
                                  style: const TextStyle(
                                      fontFamily: 'DMMono',
                                      fontSize: 11,
                                      color: ZavColors.accent)),
                            ],
                          ),
                          if (_found.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            for (final link in _found.take(8))
                              Padding(
                                padding: const EdgeInsets.only(bottom: 6),
                                child: Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 5, vertical: 2),
                                      color: ZavColors.accent,
                                      child: Text(platformOf(link),
                                          style: const TextStyle(
                                              fontFamily: 'DMMono',
                                              fontSize: 8,
                                              color: Colors.white)),
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(link,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                              fontFamily: 'DMMono',
                                              fontSize: 10)),
                                    ),
                                  ],
                                ),
                              ),
                            if (_found.length > 8)
                              Text('+${_found.length - 8} link lain',
                                  style: const TextStyle(
                                      fontFamily: 'DMMono',
                                      fontSize: 9.5,
                                      color: ZavColors.mutedFg)),
                          ],
                          if (_status.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Text(_status,
                                style: const TextStyle(
                                    fontFamily: 'DMMono',
                                    fontSize: 10,
                                    color: ZavColors.accent)),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),
                    _section('BERSIHKAN LINK', dark),
                    NeoCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Buang parameter pelacak (utm_*, fbclid, igshid, si) '
                            'supaya link pendek dan tetap mengarah ke post yang sama.',
                            style: TextStyle(
                                fontFamily: 'DMMono', fontSize: 10.5, height: 1.5),
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            controller: _clean,
                            style:
                                const TextStyle(fontFamily: 'DMMono', fontSize: 11.5),
                            decoration: const InputDecoration(
                              hintText: 'https://www.tiktok.com/…?utm_source=…',
                            ),
                            onChanged: (_) => setState(() {}),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              NeoButton(
                                label: 'Bersihkan',
                                icon: Icons.auto_fix_high,
                                small: true,
                                onTap: _runClean,
                              ),
                              if (_cleaned.isNotEmpty) ...[
                                const SizedBox(width: 8),
                                NeoButton(
                                  label: 'Salin',
                                  icon: Icons.copy,
                                  small: true,
                                  onTap: () {
                                    Clipboard.setData(
                                        ClipboardData(text: _cleaned));
                                    zavToast(context, 'Link disalin');
                                  },
                                ),
                              ],
                              const Spacer(),
                              if (_cleanPlatform.isNotEmpty)
                                Text('$_cleanPlatform · ${hostOf(_cleaned)}',
                                    style: const TextStyle(
                                        fontFamily: 'DMMono',
                                        fontSize: 9,
                                        color: ZavColors.mutedFg)),
                            ],
                          ),
                          if (_cleaned.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            SelectableText(_cleaned,
                                style: const TextStyle(
                                    fontFamily: 'DMMono',
                                    fontSize: 10.5,
                                    height: 1.5,
                                    color: ZavColors.accent)),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),
                    _section('ESTIMASI UKURAN', dark),
                    NeoCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _duration,
                                  keyboardType: TextInputType.datetime,
                                  style: const TextStyle(
                                      fontFamily: 'DMMono', fontSize: 12),
                                  onChanged: (_) => setState(() {}),
                                  decoration: const InputDecoration(
                                      labelText: 'Durasi (m:ss / h:mm:ss)'),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: TextField(
                                  controller: _bitrate,
                                  keyboardType: TextInputType.number,
                                  style: const TextStyle(
                                      fontFamily: 'DMMono', fontSize: 12),
                                  onChanged: (_) => setState(() {}),
                                  decoration:
                                      const InputDecoration(labelText: 'Bitrate kbps'),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Text(
                            estimate <= 0
                                ? 'Isi durasi dan bitrate dulu'
                                : '${seconds ~/ 60} menit ${seconds % 60} detik ≈ '
                                    '${humanBytes(estimate)}',
                            style: const TextStyle(
                                fontFamily: 'DMMono',
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: ZavColors.accent),
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            'Contoh: 1080p biasanya 4.000–6.000 kbps, 720p '
                            '2.000–3.000 kbps, audio 128–320 kbps.',
                            style: TextStyle(
                                fontFamily: 'DMMono', fontSize: 9.5, height: 1.5),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),
                    _section('NAMA FILE AMAN', dark),
                    NeoCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          TextField(
                            controller: _name,
                            style: const TextStyle(
                                fontFamily: 'DMMono', fontSize: 11.5),
                            onChanged: (_) => setState(() {}),
                            decoration: const InputDecoration(
                                labelText: 'Judul dari platform'),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              for (final ext in const ['mp4', 'mp3', 'jpg']) ...[
                                Expanded(
                                  child: GestureDetector(
                                    onTap: () => setState(() => _nameExt = ext),
                                    behavior: HitTestBehavior.opaque,
                                    child: Container(
                                      padding:
                                          const EdgeInsets.symmetric(vertical: 8),
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        color: _nameExt == ext
                                            ? ZavColors.accent
                                            : Colors.transparent,
                                        border: Border.all(
                                            color: dark
                                                ? ZavColors.darkInk
                                                : ZavColors.ink,
                                            width: 2),
                                      ),
                                      child: Text(ext.toUpperCase(),
                                          style: TextStyle(
                                              fontFamily: 'DMMono',
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w500,
                                              color: _nameExt == ext
                                                  ? Colors.white
                                                  : null)),
                                    ),
                                  ),
                                ),
                                if (ext != 'jpg') const SizedBox(width: 8),
                              ],
                            ],
                          ),
                          const SizedBox(height: 10),
                          Text(safeFileName(_name.text, ext: _nameExt),
                              style: const TextStyle(
                                  fontFamily: 'DMMono',
                                  fontSize: 11,
                                  color: ZavColors.accent)),
                          const SizedBox(height: 4),
                          const Text(
                            'Karakter \\ / : * ? " < > | dibuang, nama '
                            'dipotong 120 huruf, bentrok dapat akhiran -2.',
                            style: TextStyle(
                                fontFamily: 'DMMono', fontSize: 9.5, height: 1.5),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),
                    _section('RINGKASAN GALERI', dark),
                    ListenableBuilder(
                      listenable: widget.history,
                      builder: (context, _) {
                        final records = widget.history.records;
                        if (records.isEmpty) {
                          return NeoCard(
                            child: Text('Belum ada file tersimpan.',
                                style: TextStyle(
                                    fontFamily: 'DMMono',
                                    fontSize: 11,
                                    color: dark
                                        ? const Color(0xFFB4B4B8)
                                        : ZavColors.mutedFg)),
                          );
                        }
                        final byPlatform = <String, (int, int)>{};
                        for (final r in records) {
                          final cur = byPlatform[r.platform] ?? (0, 0);
                          byPlatform[r.platform] = (cur.$1 + 1, cur.$2 + r.bytes);
                        }
                        final (files, bytes) = widget.history.totals;
                        return NeoCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('$files file · ${formatBytes(bytes)}',
                                  style: const TextStyle(
                                      fontFamily: 'Anton',
                                      fontSize: 15,
                                      letterSpacing: 0.4)),
                              const SizedBox(height: 8),
                              for (final entry in byPlatform.entries)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 4),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Text(entry.key,
                                            style: const TextStyle(
                                                fontFamily: 'DMMono',
                                                fontSize: 10.5)),
                                      ),
                                      Text(
                                          '${entry.value.$1} · ${formatBytes(entry.value.$2)}',
                                          style: const TextStyle(
                                              fontFamily: 'DMMono',
                                              fontSize: 10,
                                              color: ZavColors.mutedFg)),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        );
                      },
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

  Widget _section(String text, bool dark) => Padding(
        padding: const EdgeInsets.only(bottom: 10, left: 2),
        child: Text(text,
            style: TextStyle(
                fontFamily: 'Anton',
                fontSize: 15,
                letterSpacing: 0.6,
                color: dark ? ZavColors.darkInk : ZavColors.ink)),
      );
}
