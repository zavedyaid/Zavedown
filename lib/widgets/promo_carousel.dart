import 'dart:async';

import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../core/ui.dart';
import '../services/promo.dart';

/// Iklan slide di beranda: kartu warna-warni yang bergeser sendiri, bisa
/// digeser manual, dan masing-masing bisa ditutup. Isinya dari server
/// (`/promo.json`), jadi iklan baru muncul tanpa update app.
class PromoCarousel extends StatefulWidget {
  const PromoCarousel({
    super.key,
    required this.slides,
    required this.onOpen,
    required this.onDismiss,
  });

  final List<PromoSlide> slides;
  final void Function(PromoSlide slide) onOpen;
  final void Function(PromoSlide slide) onDismiss;

  @override
  State<PromoCarousel> createState() => _PromoCarouselState();
}

class _PromoCarouselState extends State<PromoCarousel> {
  final PageController _pager = PageController();
  Timer? _auto;
  int _index = 0;
  bool _touching = false;

  @override
  void initState() {
    super.initState();
    _restartAuto();
  }

  @override
  void didUpdateWidget(covariant PromoCarousel old) {
    super.didUpdateWidget(old);
    if (old.slides.length != widget.slides.length) {
      _index = 0;
      if (_pager.hasClients) _pager.jumpToPage(0);
      _restartAuto();
    }
  }

  @override
  void dispose() {
    _auto?.cancel();
    _pager.dispose();
    super.dispose();
  }

  void _restartAuto() {
    _auto?.cancel();
    if (widget.slides.length < 2) return;
    _auto = Timer.periodic(const Duration(seconds: 6), (_) {
      if (!mounted || _touching || !_pager.hasClients) return;
      final next = (_index + 1) % widget.slides.length;
      _pager.animateToPage(
        next,
        duration: const Duration(milliseconds: 380),
        curve: Curves.easeOutCubic,
      );
    });
  }

  static Color _color(String hex) {
    var h = hex.replaceAll('#', '').trim();
    if (h.length == 6) h = 'ff$h';
    final v = int.tryParse(h, radix: 16) ?? 0xFFF02719;
    return Color(v);
  }

  static IconData _icon(String name) {
    switch (name) {
      case 'music':
        return Icons.music_note_outlined;
      case 'code':
        return Icons.code;
      case 'hd':
        return Icons.high_quality_outlined;
      case 'movie':
        return Icons.movie_filter_outlined;
      case 'chat':
        return Icons.chat_bubble_outline;
      case 'download':
        return Icons.download_outlined;
      default:
        return Icons.campaign_outlined;
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final slides = widget.slides;
    if (slides.isEmpty) return const SizedBox.shrink();
    final muted = dark ? const Color(0xFFB4B4B8) : ZavColors.mutedFg;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.campaign_outlined, size: 13, color: muted),
            const SizedBox(width: 5),
            Text('IKLAN',
                style: TextStyle(
                    fontFamily: 'DMMono',
                    fontSize: 9,
                    letterSpacing: 1.1,
                    color: muted)),
            const Spacer(),
            if (slides.length > 1)
              Row(
                children: [
                  for (var i = 0; i < slides.length; i++)
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      margin: const EdgeInsets.only(left: 4),
                      width: i == _index ? 14 : 5,
                      height: 5,
                      color: i == _index
                          ? (dark ? ZavColors.darkInk : ZavColors.ink)
                          : (dark ? ZavColors.darkMuted : ZavColors.muted),
                    ),
                ],
              ),
          ],
        ),
        const SizedBox(height: 7),
        // Geser sendiri, tapi berhenti selama jari masih menempel di kartu.
        Listener(
          onPointerDown: (_) => _touching = true,
          onPointerUp: (_) => _touching = false,
          onPointerCancel: (_) => _touching = false,
          child: NotificationListener<ScrollNotification>(
            onNotification: (n) {
              _touching = n is ScrollStartNotification;
              return false;
            },
            child: SizedBox(
              height: 148,
              child: PageView.builder(
                controller: _pager,
                itemCount: slides.length,
                onPageChanged: (i) => setState(() => _index = i),
                itemBuilder: (context, i) => Padding(
                  // Ruang buat shadow offset NeoCard supaya tidak ketiban kartu
                  // berikutnya.
                  padding: const EdgeInsets.only(right: 6, bottom: 6),
                  child: _slideCard(slides[i], _color(slides[i].color)),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _slideCard(PromoSlide s, Color fill) {
    return NeoCard(
      color: fill,
      borderColor: ZavColors.ink,
      padding: const EdgeInsets.fromLTRB(14, 11, 10, 11),
      offset: const Offset(4, 4),
      onTap: () => widget.onOpen(s),
      child: Stack(
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (s.tag.isNotEmpty) ...[
                    Container(
                      padding:
                          const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                      decoration: BoxDecoration(
                        border: Border.all(color: Colors.white, width: 1.5),
                      ),
                      child: Text(s.tag,
                          style: const TextStyle(
                              fontFamily: 'DMMono',
                              fontSize: 8.5,
                              height: 1.2,
                              letterSpacing: 0.6,
                              fontWeight: FontWeight.w600,
                              color: Colors.white)),
                    ),
                    const SizedBox(width: 7),
                  ],
                  Icon(_icon(s.icon), size: 15, color: Colors.white),
                ],
              ),
              const SizedBox(height: 7),
              Text(s.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontFamily: 'Anton',
                      fontSize: 21,
                      height: 1.05,
                      letterSpacing: 0.3,
                      color: Colors.white)),
              const SizedBox(height: 4),
              Expanded(
                child: Text(s.body,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontFamily: 'DMMono',
                        fontSize: 10.5,
                        height: 1.45,
                        color: Colors.white)),
              ),
              Row(
                children: [
                  Text(s.cta.toUpperCase(),
                      style: const TextStyle(
                          fontFamily: 'DMMono',
                          fontSize: 10,
                          letterSpacing: 0.6,
                          fontWeight: FontWeight.w700,
                          color: Colors.white)),
                  const SizedBox(width: 4),
                  const Icon(Icons.arrow_forward, size: 12, color: Colors.white),
                ],
              ),
            ],
          ),
          // Tutup iklan ini (30 hari); iklan lain + iklan baru tetap muncul.
          Positioned(
            top: -6,
            right: -4,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => widget.onDismiss(s),
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: Icon(Icons.close,
                    size: 14,
                    color: Colors.white.withValues(alpha: 0.85)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
