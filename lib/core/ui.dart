import 'package:flutter/material.dart';

import 'theme.dart';

/// Warm off-white / near-black page with the faint dot grid api.zavedya.id uses.
class DotBackground extends StatelessWidget {
  const DotBackground({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return CustomPaint(
      painter: _DotPainter(
        color: (dark ? Colors.white : Colors.black).withValues(alpha: 0.06),
      ),
      child: child,
    );
  }
}

class _DotPainter extends CustomPainter {
  _DotPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    const gap = 22.0;
    for (double y = 0; y < size.height; y += gap) {
      for (double x = 0; x < size.width; x += gap) {
        canvas.drawCircle(Offset(x, y), 1.1, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DotPainter old) => old.color != color;
}

/// A bordered surface with a hard offset shadow — the signature card.
class NeoCard extends StatelessWidget {
  const NeoCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.offset = ZavTheme.shadowCard,
    this.color,
    this.borderColor,
    this.width,
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Offset offset;
  final Color? color;
  final Color? borderColor;
  final double? width;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final line = borderColor ?? (dark ? ZavColors.darkInk : ZavColors.ink);
    final fill = color ?? (dark ? ZavColors.darkCard : ZavColors.card);

    final box = Container(
      width: width,
      padding: padding,
      decoration: BoxDecoration(
        color: fill,
        border: Border.all(color: line, width: 2),
        boxShadow: [BoxShadow(color: line, offset: offset, blurRadius: 0)],
      ),
      child: child,
    );

    if (onTap == null) return box;
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: box,
    );
  }
}

/// Chunky bordered button. `filled` paints the accent.
class NeoButton extends StatelessWidget {
  const NeoButton({
    super.key,
    required this.label,
    this.onTap,
    this.icon,
    this.filled = false,
    this.color,
    this.textColor,
    this.expand = false,
    this.busy = false,
    this.small = false,
  });

  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  final bool filled;
  final Color? color;
  final Color? textColor;
  final bool expand;
  final bool busy;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final line = dark ? ZavColors.darkInk : ZavColors.ink;
    final fill = color ?? (filled ? ZavColors.accent : (dark ? ZavColors.darkCard : ZavColors.card));
    final fg = textColor ?? (filled ? ZavColors.accentFg : (dark ? ZavColors.darkInk : ZavColors.ink));
    final enabled = onTap != null && !busy;

    final content = Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (busy)
          SizedBox(
            width: small ? 13 : 16,
            height: small ? 13 : 16,
            child: CircularProgressIndicator(strokeWidth: 2, color: fg),
          )
        else if (icon != null)
          Icon(icon, size: small ? 15 : 18, color: fg),
        if (icon != null || busy) const SizedBox(width: 8),
        Text(
          label.toUpperCase(),
          style: TextStyle(
            fontFamily: 'DMMono',
            fontWeight: FontWeight.w500,
            letterSpacing: 0.5,
            fontSize: small ? 11.5 : 13,
            color: fg,
          ),
        ),
      ],
    );

    return Opacity(
      opacity: enabled ? 1 : 0.55,
      child: GestureDetector(
        onTap: enabled ? onTap : null,
        behavior: HitTestBehavior.opaque,
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: small ? 12 : 16, vertical: small ? 9 : 13),
          decoration: BoxDecoration(
            color: fill,
            border: Border.all(color: line, width: 2),
            boxShadow: enabled
                ? [BoxShadow(color: line, offset: ZavTheme.shadowBtn, blurRadius: 0)]
                : null,
          ),
          child: content,
        ),
      ),
    );
  }
}

/// Small mono label with a border, used for platform / quality tags.
class NeoTag extends StatelessWidget {
  const NeoTag({super.key, required this.label, this.color, this.icon, this.textColor});
  final String label;
  final Color? color;
  final IconData? icon;
  final Color? textColor;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final line = dark ? ZavColors.darkInk : ZavColors.ink;
    final fg = textColor ?? line;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color ?? (dark ? ZavColors.darkMuted : ZavColors.muted),
        border: Border.all(color: line, width: 2),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 12, color: fg), const SizedBox(width: 4)],
          Text(
            label.toUpperCase(),
            style: TextStyle(
              fontFamily: 'DMMono',
              fontSize: 10.5,
              letterSpacing: 0.4,
              fontWeight: FontWeight.w500,
              color: fg,
            ),
          ),
        ],
      ),
    );
  }
}

/// The page header bar — white, thick bottom border, title left, actions right.
class NeoHeader extends StatelessWidget {
  const NeoHeader({super.key, this.title = 'ZaveDown', this.actions = const []});
  final String title;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final line = dark ? ZavColors.darkInk : ZavColors.ink;
    final fill = dark ? ZavColors.darkCard : ZavColors.card;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
      decoration: BoxDecoration(
        color: fill,
        border: Border(bottom: BorderSide(color: line, width: 2)),
      ),
      child: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: ZavColors.accent,
              border: Border.all(color: line, width: 2),
            ),
            child: const Icon(Icons.download_rounded, size: 17, color: Colors.white),
          ),
          const SizedBox(width: 10),
          Text(
            title.toUpperCase(),
            style: TextStyle(
              fontFamily: 'Anton',
              fontSize: 20,
              letterSpacing: 1,
              color: dark ? ZavColors.darkInk : ZavColors.ink,
            ),
          ),
          const Spacer(),
          ...actions,
        ],
      ),
    );
  }
}

class IconSquare extends StatelessWidget {
  const IconSquare({super.key, required this.icon, this.onTap, this.color, this.badge});
  final IconData icon;
  final VoidCallback? onTap;
  final Color? color;

  /// When set and > 0, a small accent square with the count sits top-right.
  final int? badge;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final line = dark ? ZavColors.darkInk : ZavColors.ink;
    final box = Container(
      width: 34,
      height: 34,
      margin: const EdgeInsets.only(left: 8),
      decoration: BoxDecoration(
        color: color ?? Colors.transparent,
        border: Border.all(color: line, width: 2),
      ),
      child: Icon(icon, size: 17, color: dark ? ZavColors.darkInk : ZavColors.ink),
    );
    final count = badge ?? 0;
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: count <= 0
          ? box
          : Stack(
              clipBehavior: Clip.none,
              children: [
                box,
                Positioned(
                  top: -7,
                  right: -7,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                    constraints: const BoxConstraints(minWidth: 16),
                    decoration: BoxDecoration(
                      color: ZavColors.accent,
                      border: Border.all(color: line, width: 1.5),
                    ),
                    child: Text(
                      count > 99 ? '99+' : '$count',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          fontFamily: 'DMMono',
                          fontSize: 9,
                          fontWeight: FontWeight.w500,
                          color: Colors.white),
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

void zavToast(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message), duration: const Duration(seconds: 3)));
}
