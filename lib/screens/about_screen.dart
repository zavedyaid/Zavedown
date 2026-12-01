import 'package:flutter/material.dart';

import '../core/anim.dart';
import '../core/theme.dart';
import '../core/ui.dart';
import '../services/updater.dart';

/// About the app and the person behind it.
class AboutScreen extends StatefulWidget {
  const AboutScreen({super.key});

  @override
  State<AboutScreen> createState() => _AboutScreenState();
}

class _AboutScreenState extends State<AboutScreen> {
  String _version = '…';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final v = await Updater.installedVersionName();
    final c = await Updater.installedVersionCode();
    if (mounted) setState(() => _version = 'v$v ($c)');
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
                title: 'Tentang',
                actions: [
                  IconSquare(icon: Icons.close, onTap: () => Navigator.of(context).pop()),
                ],
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 20, 16, 40),
                  children: [
                    _appCard(dark),
                    const SizedBox(height: 24),
                    _sectionTitle('PEMBUAT', dark),
                    _creatorCard(dark),
                    const SizedBox(height: 24),
                    _sectionTitle('TEKNOLOGI', dark),
                    _techCard(dark),
                    const SizedBox(height: 24),
                    _sectionTitle('SUMBER SCRAPE', dark),
                    _sourcesCard(dark),
                    const SizedBox(height: 24),
                    _sectionTitle('CATATAN', dark),
                    _noteCard(dark),
                    const SizedBox(height: 30),
                    Center(
                      child: Column(
                        children: [
                          Text(
                            '© 2026 ZaveDown',
                            style: TextStyle(
                              fontFamily: 'Anton',
                              fontSize: 14,
                              letterSpacing: 0.5,
                              color: dark ? ZavColors.darkInk : ZavColors.ink,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Crafted by zavedya',
                            style: TextStyle(
                              fontFamily: 'DMMono',
                              fontSize: 10.5,
                              color: dark ? const Color(0xFFB4B4B8) : ZavColors.mutedFg,
                            ),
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

  Widget _appCard(bool dark) {
    final line = dark ? ZavColors.darkInk : ZavColors.ink;
    return EnterFade(
      child: NeoCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: ZavColors.accent,
                    border: Border.all(color: line, width: 2),
                  ),
                  child: const Icon(Icons.download_rounded, size: 28, color: Colors.white),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('ZAVEDOWN',
                          style: TextStyle(
                              fontFamily: 'Anton',
                              fontSize: 24,
                              letterSpacing: 0.6,
                              color: line)),
                      const SizedBox(height: 3),
                      Text(_version,
                          style: TextStyle(
                              fontFamily: 'DMMono',
                              fontSize: 11,
                              color: dark ? const Color(0xFFB4B4B8) : ZavColors.mutedFg)),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              'Downloader all-in-one yang ambil video langsung di HP. Tempel '
              'link, pilih kualitas, simpan. Tanpa server perantara, tanpa '
              'login, tanpa iklan yang nutupin layar.',
              style: TextStyle(
                fontFamily: 'DMMono',
                fontSize: 11.5,
                height: 1.6,
                color: dark ? const Color(0xFFB4B4B8) : ZavColors.mutedFg,
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                const PulsingDot(size: 8),
                const SizedBox(width: 8),
                Text(
                  'MASIH TAHAP PENGEMBANGAN',
                  style: TextStyle(
                    fontFamily: 'DMMono',
                    fontSize: 10,
                    letterSpacing: 1,
                    fontWeight: FontWeight.w500,
                    color: dark ? ZavColors.darkInk : ZavColors.ink,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _creatorCard(bool dark) {
    final line = dark ? ZavColors.darkInk : ZavColors.ink;
    return EnterFade(
      delay: const Duration(milliseconds: 60),
      child: NeoCard(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: dark ? ZavColors.darkMuted : ZavColors.muted,
                border: Border.all(color: line, width: 2),
              ),
              alignment: Alignment.center,
              child: Text('Z',
                  style: TextStyle(
                      fontFamily: 'Anton', fontSize: 28, color: line)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('zavedya',
                      style: TextStyle(
                          fontFamily: 'Anton',
                          fontSize: 18,
                          letterSpacing: 0.4,
                          color: line)),
                  const SizedBox(height: 4),
                  Text('@zavedyaid',
                      style: const TextStyle(
                          fontFamily: 'DMMono',
                          fontSize: 11,
                          color: ZavColors.accent,
                          fontWeight: FontWeight.w500)),
                  const SizedBox(height: 8),
                  Text(
                    'Developer yang bikin ZaveDown dan sederet tool lain buat '
                    'scrape & otomasi. Suka ngulik downloader, bot, dan '
                    'backend yang jalan murah.',
                    style: TextStyle(
                      fontFamily: 'DMMono',
                      fontSize: 11,
                      height: 1.6,
                      color: dark ? const Color(0xFFB4B4B8) : ZavColors.mutedFg,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _techCard(bool dark) {
    const items = [
      'Flutter / Dart — satu basis kode untuk Android',
      'Scraper on-device (tanpa server perantara)',
      'Auto-update lewat GitHub Releases',
      'Neo-brutalist UI — sudut tajam, garis tebal, aksen merah',
    ];
    return EnterFade(
      delay: const Duration(milliseconds: 100),
      child: NeoCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final t in items)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(top: 5),
                      child: Icon(Icons.square, size: 7, color: ZavColors.accent),
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(t,
                          style: TextStyle(
                            fontFamily: 'DMMono',
                            fontSize: 11,
                            height: 1.55,
                            color: dark ? const Color(0xFFB4B4B8) : ZavColors.mutedFg,
                          )),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _sourcesCard(bool dark) {
    return EnterFade(
      delay: const Duration(milliseconds: 140),
      child: NeoCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: const [
                NeoTag(label: 'tikwm.com', icon: Icons.music_note),
                NeoTag(label: 'snaptik.app', icon: Icons.bolt),
                NeoTag(label: 'ssstik.io', icon: Icons.link),
                NeoTag(label: 'fxtwitter', icon: Icons.close),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              'TikTok & Twitter/X sudah jalan. Platform lain sedang disiapkan — '
              'tombolnya bakal aktif satu per satu.',
              style: TextStyle(
                fontFamily: 'DMMono',
                fontSize: 11,
                height: 1.6,
                color: dark ? const Color(0xFFB4B4B8) : ZavColors.mutedFg,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _noteCard(bool dark) {
    return EnterFade(
      delay: const Duration(milliseconds: 180),
      child: NeoCard(
        child: Text(
          'Semua proses jalan di HP kamu sendiri. Hasil scrape tidak dikirim, '
          'tidak disimpan, dan tidak dipublikasikan ke mana pun — link dan '
          'file cuma ada di perangkatmu. Gunakan buat simpan konten yang '
          'memang boleh kamu simpan.',
          style: TextStyle(
            fontFamily: 'DMMono',
            fontSize: 11,
            height: 1.65,
            color: dark ? const Color(0xFFB4B4B8) : ZavColors.mutedFg,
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
