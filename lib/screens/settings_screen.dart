import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../core/ui.dart';
import '../services/config.dart';
import '../services/updater.dart';
import 'update_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.config,
    required this.themeMode,
    required this.onThemeMode,
  });
  final AppConfig config;
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeMode;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  String _version = '…';
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    _loadVersion();
  }

  Future<void> _loadVersion() async {
    final v = await Updater.installedVersionName();
    final code = await Updater.installedVersionCode();
    if (mounted) setState(() => _version = 'v$v ($code)');
  }

  Future<void> _checkUpdate() async {
    setState(() => _checking = true);
    await checkAndPromptUpdate(context, widget.config, manual: true);
    if (mounted) setState(() => _checking = false);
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
                title: 'Pengaturan',
                actions: [
                  IconSquare(icon: Icons.close, onTap: () => Navigator.of(context).pop()),
                ],
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 20, 16, 40),
                  children: [
                    _sectionTitle('TAMPILAN', dark),
                    NeoCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Tema aplikasi',
                              style: TextStyle(
                                  fontFamily: 'DMMono',
                                  fontSize: 11,
                                  fontWeight: FontWeight.w500)),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              for (final entry in const [
                                (ThemeMode.system, 'Sistem'),
                                (ThemeMode.light, 'Terang'),
                                (ThemeMode.dark, 'Gelap'),
                              ]) ...[
                                Expanded(
                                  child: _modeChip(entry.$1, entry.$2),
                                ),
                                if (entry.$1 != ThemeMode.dark) const SizedBox(width: 8),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),
                    _sectionTitle('ENGINE', dark),
                    NeoCard(
                      child: Text(
                        'ZaveDown resolusi link langsung di HP — nggak lewat '
                        'server Zavedya. TikTok / IG / X / Facebook ambil dari '
                        'API scrape, YouTube dari Invidious, dan tiap platform '
                        'punya jalur cadangan kalau sumber pertamanya down.',
                        style: TextStyle(
                            fontFamily: 'DMMono',
                            fontSize: 11.5,
                            height: 1.5,
                            color: dark ? const Color(0xFFB4B4B8) : ZavColors.mutedFg),
                      ),
                    ),
                    const SizedBox(height: 24),
                    _sectionTitle('DATA', dark),
                    NeoCard(
                      padding: const EdgeInsets.all(6),
                      child: Column(
                        children: [
                          ListTile(
                            leading: const Icon(Icons.history, color: ZavColors.accent),
                            title: const Text('Hapus riwayat link',
                                style: TextStyle(fontSize: 13.5)),
                            onTap: () async {
                              await widget.config.clearHistory();
                              if (context.mounted) zavToast(context, 'Riwayat link dihapus');
                            },
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),
                    _sectionTitle('UPDATE', dark),
                    NeoCard(
                      padding: const EdgeInsets.all(6),
                      child: Column(
                        children: [
                          ListTile(
                            leading: const Icon(Icons.system_update_alt, color: ZavColors.accent),
                            title: const Text('Versi terpasang',
                                style: TextStyle(fontSize: 13.5)),
                            trailing: Text(_version,
                                style: const TextStyle(fontFamily: 'DMMono', fontSize: 12)),
                          ),
                          const Divider(height: 1),
                          ListTile(
                            leading: const Icon(Icons.refresh, color: ZavColors.accent),
                            title: const Text('Periksa update',
                                style: TextStyle(fontSize: 13.5)),
                            trailing: _checking
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  )
                                : const Icon(Icons.chevron_right),
                            onTap: _checking ? null : _checkUpdate,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),
                    _sectionTitle('TENTANG', dark),
                    NeoCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('ZAVEDOWN',
                              style: TextStyle(
                                  fontFamily: 'Anton',
                                  fontSize: 18,
                                  letterSpacing: 0.5,
                                  color: dark ? ZavColors.darkInk : ZavColors.ink)),
                          const SizedBox(height: 6),
                          const Text(
                            'Downloader serbaguna — satu API untuk semua '
                            'platform. Tanpa login, tanpa iklan yang nutupin.',
                            style: TextStyle(fontFamily: 'DMMono', fontSize: 11, height: 1.5),
                          ),
                        ],
                      ),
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

  Widget _modeChip(ThemeMode mode, String label) {
    final selected = widget.themeMode == mode;
    return GestureDetector(
      onTap: () {
        widget.onThemeMode(mode);
        setState(() {});
      },
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? ZavColors.accent : Colors.transparent,
          border: Border.all(
            color: Theme.of(context).brightness == Brightness.dark
                ? ZavColors.darkInk
                : ZavColors.ink,
            width: 2,
          ),
        ),
        child: Text(
          label.toUpperCase(),
          style: TextStyle(
            fontFamily: 'DMMono',
            fontSize: 11.5,
            fontWeight: FontWeight.w500,
            letterSpacing: 0.4,
            color: selected
                ? Colors.white
                : (Theme.of(context).brightness == Brightness.dark
                    ? ZavColors.darkInk
                    : ZavColors.ink),
          ),
        ),
      ),
    );
  }

  Widget _sectionTitle(String text, bool dark) => Padding(
        padding: const EdgeInsets.only(bottom: 10, left: 2),
        child: Text(text,
            style: TextStyle(
                fontFamily: 'Anton',
                fontSize: 15,
                letterSpacing: 0.6,
                color: dark ? ZavColors.darkInk : ZavColors.ink)),
      );
}
