import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../core/ui.dart';
import '../services/config.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.config});
  final AppConfig config;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController _base;
  late final TextEditingController _key;
  late bool _enabled;

  @override
  void initState() {
    super.initState();
    _base = TextEditingController(text: widget.config.apiBase);
    _key = TextEditingController(text: widget.config.apiKey);
    _enabled = widget.config.apiEnabled;
  }

  @override
  void dispose() {
    _base.dispose();
    _key.dispose();
    super.dispose();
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
                    _sectionTitle('FALLBACK SERVER', dark),
                    NeoCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'Pakai server kalau scraper lokal gagal '
                                  '(YouTube, Instagram, dll).',
                                  style: TextStyle(
                                      fontSize: 12.5,
                                      height: 1.4,
                                      color: dark
                                          ? const Color(0xFFB4B4B8)
                                          : ZavColors.mutedFg),
                                ),
                              ),
                              Switch(
                                value: _enabled,
                                activeThumbColor: ZavColors.accent,
                                onChanged: (v) {
                                  setState(() => _enabled = v);
                                  widget.config.apiEnabled = v;
                                },
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          const Text('Base URL',
                              style: TextStyle(
                                  fontFamily: 'DMMono',
                                  fontSize: 11,
                                  fontWeight: FontWeight.w500)),
                          const SizedBox(height: 6),
                          TextField(
                            controller: _base,
                            style: const TextStyle(fontFamily: 'DMMono', fontSize: 12.5),
                            decoration: const InputDecoration(hintText: 'https://api.zavedya.id'),
                            onChanged: (v) => widget.config.apiBase = v,
                          ),
                          const SizedBox(height: 14),
                          const Text('API Key',
                              style: TextStyle(
                                  fontFamily: 'DMMono',
                                  fontSize: 11,
                                  fontWeight: FontWeight.w500)),
                          const SizedBox(height: 6),
                          TextField(
                            controller: _key,
                            style: const TextStyle(fontFamily: 'DMMono', fontSize: 12.5),
                            decoration: const InputDecoration(hintText: 'zav_...'),
                            onChanged: (v) => widget.config.apiKey = v,
                          ),
                        ],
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
                            title: const Text('Hapus riwayat',
                                style: TextStyle(fontSize: 13.5)),
                            onTap: () async {
                              await widget.config.clearHistory();
                              if (context.mounted) zavToast(context, 'Riwayat dihapus');
                            },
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
                            'Downloader all-platform. Sumber: ssstik.io, tikwm.com, '
                            'fxtwitter + server fallback. Tampilan terinspirasi api.zavedya.id.',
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
