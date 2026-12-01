import 'dart:math' as math;

import 'package:flutter/material.dart';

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
