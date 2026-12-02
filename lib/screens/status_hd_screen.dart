import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/theme.dart';
import '../core/ui.dart';

/// Status HD — the WhatsApp round-trip: send the video to the bot, pick a
/// quality on the render page, get it back in the chat.
///
/// The heavy lifting lives on the panel (am.zavedya.id/statushd, ffmpeg); this
/// screen is the entry point plus the anti-compression checklist, because that
/// checklist is the part people get wrong.
class StatusHdScreen extends StatelessWidget {
  const StatusHdScreen({super.key});

  /// Render page (am panel). Overridable at build time for a different host.
  static const webUrl = String.fromEnvironment(
    'STATUS_HD_URL',
    defaultValue: 'https://am.zavedya.id/statushd',
  );

  /// The WhatsApp bot that renders the status (Rikka-MD).
  static const botNumber = String.fromEnvironment(
    'STATUS_HD_BOT',
    defaultValue: '84899084251',
  );

  Future<void> _open(BuildContext context, Uri uri) async {
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok && context.mounted) zavToast(context, 'Tidak bisa membuka link');
    } catch (e) {
      if (context.mounted) zavToast(context, e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final line = dark ? ZavColors.darkInk : ZavColors.ink;
    final sub = dark ? const Color(0xFFB4B4B8) : ZavColors.mutedFg;

    return Scaffold(
      body: DotBackground(
        child: SafeArea(
          child: Column(
            children: [
              NeoHeader(
                title: 'Status HD',
                actions: [
                  IconSquare(
                    icon: Icons.close,
                    onTap: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 18, 16, 40),
                  children: [
                    NeoCard(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('VIDEO JADI STATUS 1080p 60fps',
                              style: TextStyle(
                                  fontFamily: 'Anton',
                                  fontSize: 18,
                                  letterSpacing: 0.4,
                                  color: line)),
                          const SizedBox(height: 6),
                          Text(
                            'Render dikerjakan server (ffmpeg: lanczos + hqdn3d + '
                            'unsharp), hasilnya dikirim balik lewat bot WhatsApp.',
                            style: TextStyle(
                                fontFamily: 'DMMono',
                                fontSize: 10.5,
                                height: 1.55,
                                color: sub),
                          ),
                          const SizedBox(height: 12),
                          NeoButton(
                            label: 'Kirim video ke bot',
                            icon: Icons.chat_bubble_outline,
                            filled: true,
                            expand: true,
                            onTap: () => _open(
                              context,
                              Uri.parse(
                                'https://wa.me/$botNumber'
                                '?text=${Uri.encodeComponent('.statushd')}',
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          NeoButton(
                            label: 'Buka halaman render',
                            icon: Icons.open_in_new,
                            expand: true,
                            onTap: () => _open(context, Uri.parse(webUrl)),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text('CARA PAKAI',
                        style: TextStyle(
                            fontFamily: 'Anton',
                            fontSize: 15,
                            letterSpacing: 0.5,
                            color: line)),
                    const SizedBox(height: 10),
                    _step(context, '1',
                        'Kirim / reply video di WhatsApp ke bot dengan caption '
                            '.statushd. Bot membalas kode + link.'),
                    _step(context, '2',
                        'Buka link (atau tempel kode di halaman render), tekan '
                            'videonya, pilih 1080p 60fps atau 720p 60fps.'),
                    _step(context, '3',
                        'Tunggu sampai progress selesai — bot juga bilang '
                            '"lagi proses" kalau kamu tanya.'),
                    _step(context, '4',
                        'Tekan "Kirim ke WhatsApp" di web → chat bot terbuka '
                            'dengan kode terisi → tekan kirim → video masuk.'),
                    const SizedBox(height: 18),
                    Text('BIAR TIDAK KEKOMPRES',
                        style: TextStyle(
                            fontFamily: 'Anton',
                            fontSize: 15,
                            letterSpacing: 0.5,
                            color: line)),
                    const SizedBox(height: 10),
                    NeoCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _bullet(line, 'Setelan WhatsApp → Penyimpanan dan '
                              'data → Kualitas unggahan media → HD.'),
                          _bullet(line, 'Jangan tambah stiker, teks, emoji, '
                              'atau filter — WhatsApp langsung re-encode.'),
                          _bullet(line, 'Jangan upload ulang dari galeri. '
                              'Dari chat: tekan lama video → Teruskan → Status.'),
                          _bullet(line, 'Status video dibatasi ±60 detik, '
                              'potong dulu kalau lebih.'),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                    NeoCard(
                      padding: const EdgeInsets.all(12),
                      offset: ZavTheme.shadowBtn,
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(webUrl,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontFamily: 'DMMono',
                                    fontSize: 10,
                                    color: sub)),
                          ),
                          NeoButton(
                            label: 'Salin',
                            small: true,
                            icon: Icons.copy,
                            onTap: () {
                              Clipboard.setData(ClipboardData(text: webUrl));
                              zavToast(context, 'Link disalin');
                            },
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

  Widget _step(BuildContext context, String n, String text) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final line = dark ? ZavColors.darkInk : ZavColors.ink;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: NeoCard(
        padding: const EdgeInsets.all(12),
        offset: ZavTheme.shadowBtn,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 26,
              height: 26,
              alignment: Alignment.center,
              color: ZavColors.accent,
              child: Text(n,
                  style: const TextStyle(
                      fontFamily: 'Anton',
                      fontSize: 14,
                      color: Colors.white)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(text,
                  style: TextStyle(
                      fontFamily: 'DMMono',
                      fontSize: 11,
                      height: 1.55,
                      color: line)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _bullet(Color line, String text) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('›  ',
                style: TextStyle(
                    fontFamily: 'DMMono',
                    fontSize: 11,
                    color: ZavColors.accent,
                    fontWeight: FontWeight.w700)),
            Expanded(
              child: Text(text,
                  style: TextStyle(
                      fontFamily: 'DMMono',
                      fontSize: 10.5,
                      height: 1.55,
                      color: line)),
            ),
          ],
        ),
      );
}
