import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/theme.dart';
import '../core/ui.dart';
import '../services/backup.dart';
import '../services/config.dart';
import '../services/history_store.dart';

/// Backup & pulihkan setelan + favorit + daftar galeri lewat clipboard.
/// File medianya tidak ikut — ini untuk pindah preferensi antar HP.
class BackupScreen extends StatefulWidget {
  const BackupScreen({super.key, required this.config, required this.history});
  final AppConfig config;
  final HistoryStore history;

  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  final _paste = TextEditingController();
  String _status = '';
  bool _busy = false;

  @override
  void dispose() {
    _paste.dispose();
    super.dispose();
  }

  Future<void> _export() async {
    final text = AppBackup.export(widget.config, widget.history);
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    setState(() => _status =
        'Backup ${text.length} karakter disalin ke clipboard. Tempel di catatan/chat.');
    zavToast(context, 'Backup disalin');
  }

  Future<void> _restore([String? text]) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      var raw = text;
      if (raw == null || raw.trim().isEmpty) {
        raw = (await Clipboard.getData('text/plain'))?.text;
      }
      if (raw == null || raw.trim().isEmpty) {
        throw Exception('Clipboard kosong — salin teks backup dulu');
      }
      final (favorites, settings) =
          await AppBackup.restore(raw, widget.config, widget.history);
      if (!mounted) return;
      setState(() => _status =
          'Dipulihkan: $settings setelan, $favorites bintang favorit.');
      zavToast(context, 'Backup dipulihkan');
    } catch (e) {
      if (mounted) setState(() => _status = 'Gagal: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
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
                title: 'Backup',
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
                      'Menyimpan setelan, kata kunci pencarian, dan bintang '
                      'favorit sebagai JSON di clipboard. Tidak termasuk file '
                      'media — file tetap di folder Download/ZaveDown.',
                      style: TextStyle(
                          fontFamily: 'DMMono',
                          fontSize: 10.5,
                          height: 1.5,
                          color: dark
                              ? const Color(0xFFB4B4B8)
                              : ZavColors.mutedFg),
                    ),
                    const SizedBox(height: 16),
                    NeoButton(
                      label: 'Salin backup',
                      icon: Icons.copy_all,
                      expand: true,
                      filled: true,
                      onTap: _export,
                    ),
                    const SizedBox(height: 10),
                    NeoButton(
                      label: 'Pulihkan dari clipboard',
                      icon: Icons.restore,
                      expand: true,
                      busy: _busy,
                      onTap: _busy ? null : () => _restore(),
                    ),
                    const SizedBox(height: 18),
                    TextField(
                      controller: _paste,
                      minLines: 4,
                      maxLines: 10,
                      style:
                          const TextStyle(fontFamily: 'DMMono', fontSize: 10.5),
                      decoration: const InputDecoration(
                        labelText: 'Atau tempel JSON backup di sini',
                      ),
                    ),
                    const SizedBox(height: 10),
                    NeoButton(
                      label: 'Pulihkan dari teks',
                      icon: Icons.download_done,
                      expand: true,
                      small: true,
                      onTap: _busy || _paste.text.trim().isEmpty
                          ? null
                          : () => _restore(_paste.text),
                    ),
                    if (_status.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      NeoCard(
                        child: Text(_status,
                            style: const TextStyle(
                                fontFamily: 'DMMono',
                                fontSize: 10.5,
                                height: 1.5)),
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
