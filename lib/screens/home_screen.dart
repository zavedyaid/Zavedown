import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/theme.dart';
import '../core/ui.dart';
import '../models/media.dart';
import '../services/config.dart';
import '../services/download_manager.dart';
import '../services/engine.dart';
import '../services/history_store.dart';
import '../services/platform.dart';
import '../services/providers/provider.dart';
import '../services/updater.dart';
import 'gallery_screen.dart';
import 'queue_screen.dart';
import 'result_screen.dart';
import 'settings_screen.dart';
import 'update_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.config,
    required this.engine,
    required this.history,
    required this.manager,
    required this.themeMode,
    required this.onThemeMode,
  });

  final AppConfig config;
  final DownloadEngine engine;
  final HistoryStore history;
  final DownloadManager manager;
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeMode;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _controller = TextEditingController();
  bool _busy = false;
  String _status = '';
  late List<String> _history;

  static const _platforms = [
    'TikTok',
    'Twitter / X',
    'Tanpa watermark',
    'Scrape di HP',
    'Tanpa server',
    'Tanpa API key',
  ];

  @override
  void initState() {
    super.initState();
    _history = widget.config.history;
    // Auto update check — throttled, silent unless a newer build exists.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (Updater.dueForAutoCheck(widget.config.lastUpdateCheck)) {
        checkAndPromptUpdate(context, widget.config);
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData('text/plain');
    final text = data?.text?.trim();
    if (text == null || text.isEmpty) {
      zavToast(context, 'Clipboard kosong');
      return;
    }
    _controller.text = text;
    setState(() {});
  }

  void _openQueue() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => QueueScreen(manager: widget.manager)),
    );
  }

  void _openGallery() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => GalleryScreen(history: widget.history)),
    );
  }

  Future<void> _submit([String? preset]) async {
    final raw = (preset ?? _controller.text).trim();
    // A paste can hold one link or a whole batch — split on any whitespace and
    // keep whatever looks like a URL.
    final links = raw.split(RegExp(r'\s+')).where(looksLikeUrl).toList();
    if (links.isEmpty) {
      zavToast(context, 'Tempel link yang valid dulu');
      return;
    }
    FocusScope.of(context).unfocus();
    if (links.length == 1) {
      await _submitSingle(links.first);
    } else {
      await _submitBatch(links);
    }
  }

  Future<void> _submitSingle(String url) async {
    setState(() {
      _busy = true;
      _status = 'Menghubungi sumber…';
    });

    try {
      final result = await widget.engine.resolve(url);
      await widget.config.addHistory(url);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _history = widget.config.history;
        _status = '';
      });
      await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => ResultScreen(
          result: result,
          config: widget.config,
          manager: widget.manager,
        ),
      ));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _status = '';
      });
      final msg = e is ResolveError ? e.message : e.toString();
      _showError(msg);
    }
  }

  Future<void> _submitBatch(List<String> links) async {
    setState(() {
      _busy = true;
      _status = 'Menyelesaikan 0/${links.length}…';
    });

    var ok = 0;
    var failed = 0;
    for (var i = 0; i < links.length; i++) {
      if (!mounted) return;
      setState(() => _status = 'Menyelesaikan ${i + 1}/${links.length}…');
      try {
        final result = await widget.engine.resolve(links[i]);
        widget.manager.enqueue(result, bestOption(result));
        await widget.config.addHistory(links[i]);
        ok++;
      } catch (_) {
        failed++;
      }
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _status = '';
      _history = widget.config.history;
    });
    zavToast(
      context,
      '$ok link masuk antrian${failed > 0 ? ', $failed gagal' : ''}',
    );
    _openQueue();
  }

  void _showError(String message) {
    showDialog<void>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: Theme.of(context).brightness == Brightness.dark
            ? ZavColors.darkCard
            : ZavColors.card,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.zero,
          side: BorderSide(color: ZavColors.ink, width: 2),
        ),
        title: const Text('Gagal mengambil link',
            style: TextStyle(fontFamily: 'Anton', letterSpacing: 0.5)),
        content: SingleChildScrollView(
          child: Text(message,
              style: const TextStyle(fontFamily: 'DMMono', fontSize: 12, height: 1.5)),
        ),
        actions: [
          NeoButton(
            label: 'Tutup',
            filled: true,
            small: true,
            onTap: () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      body: DotBackground(
        child: SafeArea(
          child: Column(
            children: [
              ListenableBuilder(
                listenable: widget.manager,
                builder: (context, _) => NeoHeader(
                  actions: [
                    IconSquare(
                      icon: Icons.download_for_offline_outlined,
                      badge: widget.manager.activeCount,
                      onTap: _openQueue,
                    ),
                    IconSquare(icon: Icons.photo_library_outlined, onTap: _openGallery),
                    IconSquare(
                      icon: Icons.settings,
                      onTap: () async {
                        await Navigator.of(context).push(MaterialPageRoute(
                          builder: (_) => SettingsScreen(
                            config: widget.config,
                            themeMode: widget.themeMode,
                            onThemeMode: widget.onThemeMode,
                          ),
                        ));
                        setState(() {});
                      },
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 20, 16, 40),
                  children: [
                    _hero(dark),
                    const SizedBox(height: 22),
                    _inputCard(),
                    const SizedBox(height: 18),
                    _platformStrip(dark),
                    if (_history.isNotEmpty) ...[
                      const SizedBox(height: 26),
                      _historySection(dark),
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

  Widget _hero(bool dark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'SCRAPE LANGSUNG\nDI HP',
          style: TextStyle(
            fontFamily: 'Anton',
            fontSize: 34,
            height: 1.05,
            letterSpacing: 0.5,
            color: dark ? ZavColors.darkInk : ZavColors.ink,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Tempel satu link — atau banyak sekaligus, satu per baris. ZaveDown '
          'ambil videonya lewat scraper yang jalan di HP (TikTok & Twitter/X), '
          'tanpa server, tanpa API key.',
          style: TextStyle(
            fontFamily: 'DMMono',
            fontSize: 12,
            height: 1.5,
            color: dark ? const Color(0xFFB4B4B8) : ZavColors.mutedFg,
          ),
        ),
      ],
    );
  }

  Widget _inputCard() {
    return NeoCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _controller,
            maxLines: 5,
            minLines: 1,
            keyboardType: TextInputType.multiline,
            style: const TextStyle(fontFamily: 'DMMono', fontSize: 13),
            decoration: const InputDecoration(hintText: 'https://... (bisa banyak, 1 per baris)'),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              NeoButton(label: 'Tempel', icon: Icons.content_paste, small: true, onTap: _paste),
              const Spacer(),
              NeoButton(
                label: _busy ? 'Mencari…' : 'Download',
                icon: Icons.arrow_downward,
                filled: true,
                busy: _busy,
                onTap: _busy ? null : () => _submit(),
              ),
            ],
          ),
          if (_status.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(_status,
                style: TextStyle(
                    fontFamily: 'DMMono',
                    fontSize: 11,
                    color: Theme.of(context).brightness == Brightness.dark
                        ? const Color(0xFFB4B4B8)
                        : ZavColors.mutedFg)),
          ],
        ],
      ),
    );
  }

  Widget _platformStrip(bool dark) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [for (final p in _platforms) NeoTag(label: p)],
    );
  }

  Widget _historySection(bool dark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text('TERAKHIR',
                style: TextStyle(
                    fontFamily: 'Anton',
                    fontSize: 16,
                    letterSpacing: 0.5,
                    color: dark ? ZavColors.darkInk : ZavColors.ink)),
            const Spacer(),
            GestureDetector(
              onTap: () async {
                await widget.config.clearHistory();
                setState(() => _history = widget.config.history);
              },
              child: Text('HAPUS',
                  style: TextStyle(
                      fontFamily: 'DMMono',
                      fontSize: 11,
                      color: ZavColors.accent,
                      fontWeight: FontWeight.w500)),
            ),
          ],
        ),
        const SizedBox(height: 12),
        for (final url in _history.take(6))
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: NeoCard(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              offset: ZavTheme.shadowBtn,
              onTap: () {
                _controller.text = url;
                _submit(url);
              },
              child: Row(
                children: [
                  const Icon(Icons.link, size: 16, color: ZavColors.accent),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      url,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontFamily: 'DMMono', fontSize: 11.5),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
