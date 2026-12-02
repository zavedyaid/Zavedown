import 'package:flutter/material.dart';

import '../core/anim.dart';
import '../core/theme.dart';
import '../core/ui.dart';

class _Step {
  const _Step(this.n, this.title, this.body, this.asset);
  final String n;
  final String title;
  final String body;
  final String asset;
}

const _steps = <_Step>[
  _Step(
    '01',
    'Salin link videonya',
    'Buka TikTok, Instagram, X, atau YouTube. Tap tombol Share lalu pilih '
        'Copy Link. Link apa aja dari app-nya — gak perlu buka browser.',
    'assets/howto/step1.png',
  ),
  _Step(
    '02',
    'Tempel di kolom atas',
    'Balik ke ZaveDown, tempel link ke kolom pencarian. Bisa banyak sekaligus '
        '— satu link per baris — lalu tekan Download.',
    'assets/howto/step2.png',
  ),
  _Step(
    '03',
    'Pilih format & kualitas',
    'Mau video HD tanpa watermark, video biasa, atau audio MP3? Pilih '
        'formatnya. Atur prioritas unduhan kalau lagi banyak antrean.',
    'assets/howto/step3.png',
  ),
  _Step(
    '04',
    'Tekan Download',
    'File langsung diproses dan disimpan ke HP. Hasilnya nongol di Galeri — '
        'tinggal dibuka atau dibagikan ke mana aja.',
    'assets/howto/step4.png',
  ),
];

/// "How to Use This Downloader" — the 4 steps, each with a hand-drawn doodle.
class HowToSection extends StatelessWidget {
  const HowToSection({super.key});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionLabel('CARA PAKAI'),
        const SizedBox(height: 4),
        Text(
          'How to Use This Downloader',
          style: TextStyle(
            fontFamily: 'Anton',
            fontSize: 22,
            letterSpacing: 0.5,
            height: 1.1,
            color: dark ? ZavColors.darkInk : ZavColors.ink,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Empat langkah doang — dari nyalin link sampai file-nya masuk ke HP. '
          'Gak ada iklan yang nutupin, gak ada timer.',
          style: TextStyle(
            fontFamily: 'DMMono',
            fontSize: 11.5,
            height: 1.6,
            color: dark ? const Color(0xFFB4B4B8) : ZavColors.mutedFg,
          ),
        ),
        const SizedBox(height: 18),
        for (var i = 0; i < _steps.length; i++)
          EnterFade(
            delay: Duration(milliseconds: 60 * i),
            child: Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: _stepCard(context, _steps[i], i.isEven),
            ),
          ),
      ],
    );
  }

  Widget _stepCard(BuildContext context, _Step step, bool imageLeft) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final art = Container(
      width: 108,
      height: 108,
      decoration: BoxDecoration(
        color: dark ? ZavColors.darkMuted : ZavColors.muted,
        border: Border.all(
          color: dark ? ZavColors.darkInk : ZavColors.ink,
          width: 2,
        ),
      ),
      child: Image.asset(step.asset, fit: BoxFit.contain),
    );
    final text = Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'STEP ${step.n}',
            style: const TextStyle(
              fontFamily: 'DMMono',
              fontSize: 10.5,
              letterSpacing: 1.5,
              fontWeight: FontWeight.w500,
              color: ZavColors.accent,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            step.title,
            style: TextStyle(
              fontFamily: 'Anton',
              fontSize: 17,
              letterSpacing: 0.3,
              color: dark ? ZavColors.darkInk : ZavColors.ink,
            ),
          ),
          const SizedBox(height: 7),
          Text(
            step.body,
            style: TextStyle(
              fontFamily: 'DMMono',
              fontSize: 11,
              height: 1.55,
              color: dark ? const Color(0xFFB4B4B8) : ZavColors.mutedFg,
            ),
          ),
        ],
      ),
    );

    return NeoCard(
      padding: const EdgeInsets.all(12),
      offset: ZavTheme.shadowBtn,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: imageLeft
            ? [art, const SizedBox(width: 12), text]
            : [text, const SizedBox(width: 12), art],
      ),
    );
  }
}

class _Feature {
  const _Feature(this.icon, this.title, this.body);
  final IconData icon;
  final String title;
  final String body;
}

const _features = <_Feature>[
  _Feature(
    Icons.speed,
    'Priority Level',
    'Atur alokasi bandwidth unduhan antara High, Medium, atau Low.',
  ),
  _Feature(
    Icons.playlist_add,
    'Queue Download',
    'Masukkan banyak video ke antrean dan proses berurutan otomatis.',
  ),
  _Feature(
    Icons.workspace_premium_outlined,
    'No Watermark',
    'Simpan video kualitas tertinggi tanpa watermark sama sekali.',
  ),
  _Feature(
    Icons.all_inclusive,
    'All-in-one',
    'TikTok, IG, X, YouTube, Facebook, Pinterest, TeraBox di satu aplikasi.',
  ),
  _Feature(
    Icons.search,
    'Cari di dalam app',
    'Cari video, foto, atau audio tanpa keluar app — hasilnya langsung bisa diunduh.',
  ),
  _Feature(
    Icons.collections_outlined,
    'Foto jadi video',
    'Postingan slide bisa disimpan sebagai ZIP atau dirender jadi video MP4.',
  ),
  _Feature(
    Icons.bolt,
    'Gratis & Cepat',
    'Tanpa login, tanpa langganan. Tempel link, langsung jalan.',
  ),
];

/// The feature grid — the "Priority Level / Queue / No Watermark" cards.
class FeatureGrid extends StatelessWidget {
  const FeatureGrid({super.key});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionLabel('KENAPA ZAVEDOWN'),
        const SizedBox(height: 4),
        Text(
          'Yang kamu dapat',
          style: TextStyle(
            fontFamily: 'Anton',
            fontSize: 22,
            letterSpacing: 0.5,
            color: dark ? ZavColors.darkInk : ZavColors.ink,
          ),
        ),
        const SizedBox(height: 16),
        LayoutBuilder(
          builder: (context, c) {
            final w = (c.maxWidth - 12) / 2;
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (var i = 0; i < _features.length; i++)
                  EnterFade(
                    delay: Duration(milliseconds: 50 * i),
                    child: SizedBox(
                      width: w,
                      child: _featureCard(context, _features[i]),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _featureCard(BuildContext context, _Feature f) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return NeoCard(
      padding: const EdgeInsets.all(12),
      offset: ZavTheme.shadowBtn,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: ZavColors.accent,
              border: Border.all(
                color: dark ? ZavColors.darkInk : ZavColors.ink,
                width: 2,
              ),
            ),
            child: Icon(f.icon, size: 18, color: Colors.white),
          ),
          const SizedBox(height: 10),
          Text(
            f.title,
            style: TextStyle(
              fontFamily: 'Anton',
              fontSize: 14,
              letterSpacing: 0.3,
              color: dark ? ZavColors.darkInk : ZavColors.ink,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            f.body,
            style: TextStyle(
              fontFamily: 'DMMono',
              fontSize: 10,
              height: 1.5,
              color: dark ? const Color(0xFFB4B4B8) : ZavColors.mutedFg,
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(width: 18, height: 3, color: ZavColors.accent),
        const SizedBox(width: 8),
        Text(
          text,
          style: const TextStyle(
            fontFamily: 'DMMono',
            fontSize: 10.5,
            letterSpacing: 2,
            fontWeight: FontWeight.w500,
            color: ZavColors.accent,
          ),
        ),
      ],
    );
  }
}
