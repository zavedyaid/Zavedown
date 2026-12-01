import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/media.dart';
import 'theme.dart';

/// A small dot that pulses — used for the "system status" indicator.
class PulsingDot extends StatefulWidget {
  const PulsingDot({super.key, this.color = ZavColors.ok, this.size = 9});
  final Color color;
  final double size;

  @override
  State<PulsingDot> createState() => _PulsingDotState();
}

class _PulsingDotState extends State<PulsingDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (_, __) {
        final t = _c.value;
        final halo = 0.35 * (1 - t);
        return SizedBox(
          width: widget.size * 2.4,
          height: widget.size * 2.4,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Container(
                width: widget.size * (1 + t),
                height: widget.size * (1 + t),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: widget.color.withValues(alpha: halo),
                ),
              ),
              Container(
                width: widget.size,
                height: widget.size,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: widget.color,
                  border: Border.all(color: ZavColors.ink, width: 1.5),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Fades + slides its child in once, when first built. [delay] staggers a list.
class EnterFade extends StatefulWidget {
  const EnterFade({
    super.key,
    required this.child,
    this.delay = Duration.zero,
    this.offset = const Offset(0, 0.14),
  });
  final Widget child;
  final Duration delay;
  final Offset offset;

  @override
  State<EnterFade> createState() => _EnterFadeState();
}

class _EnterFadeState extends State<EnterFade>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 520));
  late final Animation<double> _fade =
      CurvedAnimation(parent: _c, curve: Curves.easeOutCubic);

  @override
  void initState() {
    super.initState();
    Future<void>.delayed(widget.delay, () {
      if (mounted) _c.forward();
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _fade,
      builder: (_, child) => Opacity(
        opacity: _fade.value,
        child: FractionalTranslation(
          translation: Offset(
            widget.offset.dx * (1 - _fade.value),
            widget.offset.dy * (1 - _fade.value),
          ),
          child: child,
        ),
      ),
      child: widget.child,
    );
  }
}

/// The web-style loader: three chunky bars bouncing in sequence with a label.
class ZavLoader extends StatefulWidget {
  const ZavLoader({super.key, this.label = 'MEMPROSES…'});
  final String label;

  @override
  State<ZavLoader> createState() => _ZavLoaderState();
}

class _ZavLoaderState extends State<ZavLoader>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 900))
        ..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final line = dark ? ZavColors.darkInk : ZavColors.ink;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 34,
          height: 16,
          child: AnimatedBuilder(
            animation: _c,
            builder: (_, __) => Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: List.generate(3, (i) {
                final phase = (_c.value + i * 0.22) % 1.0;
                final h = 6 + 10 * (0.5 - (phase - 0.5).abs()) * 2;
                return Container(width: 7, height: h, color: ZavColors.accent);
              }),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Text(
          widget.label,
          style: TextStyle(
            fontFamily: 'DMMono',
            fontSize: 11.5,
            letterSpacing: 0.6,
            color: line,
          ),
        ),
      ],
    );
  }
}

/// A full-screen translucent loader shown while a link resolves.
class LoadingOverlay extends StatelessWidget {
  const LoadingOverlay({super.key, required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Positioned.fill(
      child: Container(
        color: (dark ? Colors.black : Colors.white).withValues(alpha: 0.55),
        alignment: Alignment.center,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const _SpinnerSquares(),
            const SizedBox(height: 16),
            Text(
              label.toUpperCase(),
              style: TextStyle(
                fontFamily: 'Anton',
                fontSize: 16,
                letterSpacing: 1,
                color: dark ? ZavColors.darkInk : ZavColors.ink,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SpinnerSquares extends StatefulWidget {
  const _SpinnerSquares();

  @override
  State<_SpinnerSquares> createState() => _SpinnerSquaresState();
}

class _SpinnerSquaresState extends State<_SpinnerSquares>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1600))
        ..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (_, __) => Transform.rotate(
        angle: _c.value * 2 * math.pi,
        child: SizedBox(
          width: 54,
          height: 54,
          child: Stack(
            children: [
              for (var i = 0; i < 4; i++)
                Positioned(
                  left: i.isEven ? 0 : 34,
                  top: i < 2 ? 0 : 34,
                  child: Transform.rotate(
                    angle: _c.value * 2 * math.pi + i,
                    child: Container(
                      width: 20,
                      height: 20,
                      decoration: BoxDecoration(
                        color: i == 0 ? ZavColors.accent : Colors.transparent,
                        border: Border.all(
                          color: Theme.of(context).brightness == Brightness.dark
                              ? ZavColors.darkInk
                              : ZavColors.ink,
                          width: 2,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Continuously scrolling row — used for the platform strip so it never looks
/// static. Measures its own content width and loops seamlessly.
class Marquee extends StatefulWidget {
  const Marquee({super.key, required this.children, this.gap = 8, this.speed = 40});
  final List<Widget> children;
  final double gap;
  final double speed; // px per second

  @override
  State<Marquee> createState() => _MarqueeState();
}

class _MarqueeState extends State<Marquee> with SingleTickerProviderStateMixin {
  final _key = GlobalKey();
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(seconds: 30))
        ..repeat();
  double _copyWidth = 0;

  void _measure() {
    final box = _key.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final w = box.size.width;
    if (w > 0 && w != _copyWidth && mounted) {
      setState(() => _copyWidth = w);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget copy() => Row(
          key: _key,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final c in widget.children)
              Padding(
                padding: EdgeInsets.only(right: widget.gap),
                child: c,
              ),
          ],
        );

    return ClipRect(
      child: SizedBox(
        height: 40,
        child: Stack(
          children: [
            // Hidden copy used only to measure the natural width.
            Offstage(
              offstage: true,
              child: Builder(
                builder: (context) {
                  WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
                  return copy();
                },
              ),
            ),
            AnimatedBuilder(
              animation: _c,
              builder: (_, __) {
                final w = _copyWidth;
                if (w <= 0) return const SizedBox.shrink();
                final dx = -(_c.value * w);
                return Transform.translate(
                  offset: Offset(dx, 0),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Enough copies to cover the widest phone twice over.
                      for (var i = 0; i < 6; i++)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (final c in widget.children)
                              Padding(
                                padding: EdgeInsets.only(right: widget.gap),
                                child: c,
                              ),
                          ],
                        ),
                    ],
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// Reveals [text] word by word — each word slides up and fades in, staggered.
/// Wraps naturally, so it works for multi-line headlines.
class StaggerText extends StatefulWidget {
  const StaggerText(
    this.text, {
    super.key,
    required this.style,
    this.stagger = 55,
    this.duration = 460,
    this.delay = 0,
    this.align = TextAlign.left,
  });

  final String text;
  final TextStyle style;
  final int stagger; // ms between words
  final int duration;
  final int delay; // ms before the first word
  final TextAlign align;

  @override
  State<StaggerText> createState() => _StaggerTextState();
}

class _StaggerTextState extends State<StaggerText>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: Duration(
        milliseconds: widget.duration +
            widget.stagger * widget.text.split(' ').length +
            widget.delay),
  );

  @override
  void initState() {
    super.initState();
    Future<void>.delayed(Duration(milliseconds: widget.delay), () {
      if (mounted) _c.forward();
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final words = widget.text.split(' ');
    final rise = (widget.style.fontSize ?? 14) * 0.55;
    return Wrap(
      alignment: widget.align == TextAlign.center
          ? WrapAlignment.center
          : WrapAlignment.start,
      children: [
        for (var i = 0; i < words.length; i++)
          _word(words[i], i, rise, words.length),
      ],
    );
  }

  Widget _word(String word, int i, double rise, int total) {
    final start = (widget.stagger * i) / (_c.duration?.inMilliseconds ?? 1);
    final end = start +
        widget.duration / (_c.duration?.inMilliseconds ?? 1);
    return AnimatedBuilder(
      animation: _c,
      builder: (_, __) {
        final t = ((_c.value - start) / (end - start)).clamp(0.0, 1.0);
        final e = Curves.easeOutCubic.transform(t);
        return Padding(
          padding: EdgeInsets.only(right: (widget.style.fontSize ?? 14) * 0.26),
          child: Opacity(
            opacity: e,
            child: Transform.translate(
              offset: Offset(0, rise * (1 - e)),
              child: Text(word, style: widget.style),
            ),
          ),
        );
      },
    );
  }
}

/// Counts up to [value] on first build — used for the stat row.
class AnimatedCount extends StatelessWidget {
  const AnimatedCount(
    this.value, {
    super.key,
    required this.style,
    this.duration = const Duration(milliseconds: 950),
  });

  final int? value;
  final TextStyle style;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    final target = (value ?? 0).toDouble();
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: target),
      duration: duration,
      curve: Curves.easeOutCubic,
      builder: (_, v, __) => Text(formatCount(v.round()), style: style),
    );
  }
}

/// The ZaveDown mark: an angular, interlocking "ZD" monogram in the Flutter
/// palette. Same geometry as the launcher icon (`tool/gen_icon.py`) — the "Z"
/// and "D" share a seam, and the overlap is painted in the mid tone.
class ZavLogo extends StatefulWidget {
  const ZavLogo({super.key, this.height = 26, this.animated = true});

  /// Height of the mark; the width follows the mark's own aspect ratio.
  final double height;
  final bool animated;

  @override
  State<ZavLogo> createState() => _ZavLogoState();
}

class _ZavLogoState extends State<ZavLogo> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1700),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = Size(widget.height * _ZavMark.aspect, widget.height);
    final painted = CustomPaint(
      size: size,
      painter: const _ZavMarkPainter(),
    );
    if (!widget.animated) return painted;
    return AnimatedBuilder(
      animation: _c,
      // The mark itself never repaints — only the transform changes.
      child: painted,
      builder: (_, child) => Transform.scale(
        scale: 1 + Curves.easeInOut.transform(_c.value) * 0.05,
        child: child,
      ),
    );
  }
}

/// Geometry in the 100-unit design space; the bounding box is (8,14)-(92,86).
class _ZavMark {
  static const double x0 = 8, y0 = 14, x1 = 92, y1 = 86;
  static const double aspect = (x1 - x0) / (y1 - y0);

  static const List<Offset> z = [
    Offset(8, 14), Offset(48, 14), Offset(48, 29), Offset(28, 71), Offset(48, 71),
    Offset(48, 86), Offset(8, 86), Offset(8, 71), Offset(28, 29), Offset(8, 29),
  ];
  static const Rect stem = Rect.fromLTRB(44, 14, 58, 86);
  static const List<Offset> bowl = [
    Offset(58, 14), Offset(78, 14), Offset(92, 32), Offset(92, 68),
    Offset(78, 86), Offset(58, 86),
  ];
  static const List<Offset> hole = [
    Offset(58, 29), Offset(74, 29), Offset(80, 42), Offset(80, 58),
    Offset(74, 71), Offset(58, 71),
  ];
}

class _ZavMarkPainter extends CustomPainter {
  const _ZavMarkPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.height / (_ZavMark.y1 - _ZavMark.y0);
    Offset p(double x, double y) =>
        Offset((x - _ZavMark.x0) * k, (y - _ZavMark.y0) * k);
    Offset q(Offset o) => p(o.dx, o.dy);

    final stem = Path()
      ..addRect(Rect.fromPoints(q(_ZavMark.stem.topLeft), q(_ZavMark.stem.bottomRight)));
    final bowl = Path()..addPolygon(_ZavMark.bowl.map(q).toList(), true);
    final hole = Path()..addPolygon(_ZavMark.hole.map(q).toList(), true);
    final dPath = Path.combine(
      PathOperation.difference,
      Path.combine(PathOperation.union, stem, bowl),
      hole,
    );
    final zPath = Path()..addPolygon(_ZavMark.z.map(q).toList(), true);

    canvas.drawPath(dPath, Paint()..color = ZavColors.brandDark);
    canvas.drawPath(zPath, Paint()..color = ZavColors.brandLight);
    canvas.drawPath(
      Path.combine(PathOperation.intersect, zPath, dPath),
      Paint()..color = ZavColors.brandMid,
    );
  }

  @override
  bool shouldRepaint(covariant _ZavMarkPainter oldDelegate) => false;
}

/// Fade + slight rise page transition, so navigation matches the card motion.
Route<T> zavRoute<T>(Widget page) => PageRouteBuilder<T>(
      transitionDuration: const Duration(milliseconds: 300),
      reverseTransitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (_, __, ___) => page,
      transitionsBuilder: (_, animation, __, child) {
        final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween(begin: const Offset(0, 0.035), end: Offset.zero)
                .animate(curved),
            child: child,
          ),
        );
      },
    );
