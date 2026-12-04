import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/updater.dart';
import 'anim.dart';
import 'theme.dart';

/// Warm off-white / near-black page with the faint dot grid the Zavedya UI uses.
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
/// With [onTap] it presses into its own shadow on touch.
class NeoCard extends StatefulWidget {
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
  State<NeoCard> createState() => _NeoCardState();
}

class _NeoCardState extends State<NeoCard> {
  bool _down = false;

  void _set(bool v) {
    if (widget.onTap == null || _down == v) return;
    setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final line = widget.borderColor ?? (dark ? ZavColors.darkInk : ZavColors.ink);
    final fill = widget.color ?? (dark ? ZavColors.darkCard : ZavColors.card);
    final shift = _down ? const Offset(2, 2) : Offset.zero;

    final box = AnimatedContainer(
      duration: const Duration(milliseconds: 90),
      curve: Curves.easeOut,
      width: widget.width,
      padding: widget.padding,
      transform: Matrix4.translationValues(shift.dx, shift.dy, 0),
      decoration: BoxDecoration(
        color: fill,
        border: Border.all(color: line, width: 2),
        boxShadow: [
          BoxShadow(
            color: line,
            offset: _down
                ? Offset(widget.offset.dx - 2, widget.offset.dy - 2)
                : widget.offset,
            blurRadius: 0,
          ),
        ],
      ),
      child: widget.child,
    );

    if (widget.onTap == null) return box;
    return GestureDetector(
      onTap: widget.onTap,
      onTapDown: (_) => _set(true),
      onTapUp: (_) => _set(false),
      onTapCancel: () => _set(false),
      behavior: HitTestBehavior.opaque,
      child: box,
    );
  }
}

/// Chunky bordered button. `filled` paints the accent; presses into the shadow.
class NeoButton extends StatefulWidget {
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
  State<NeoButton> createState() => _NeoButtonState();
}

/// The one download button in the app. It watches [updateGate] and, while a
/// newer build is pending, refuses to start a download — it reads "Update dulu",
/// looks disabled, and routes the tap to [onBlocked] (the update dialog).
///
/// Every download entry point uses this, so the gate cannot be bypassed by
/// adding a screen later and forgetting to wire it up.
class DownloadGateButton extends StatelessWidget {
  const DownloadGateButton({
    super.key,
    required this.onDownload,
    required this.onBlocked,
    this.busy = false,
    this.expand = false,
    this.small = false,
    this.idleLabel = 'Download',
    this.busyLabel = 'Mencari…',
    this.idleIcon = Icons.arrow_downward,
  });

  final VoidCallback onDownload;

  /// Called instead of [onDownload] while an update is pending.
  final VoidCallback onBlocked;

  final bool busy;
  final bool expand;
  final bool small;
  final String idleLabel;
  final String busyLabel;
  final IconData idleIcon;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return ValueListenableBuilder<UpdateInfo?>(
      valueListenable: updateGate,
      builder: (_, pending, __) {
        final blocked = pending != null;
        return NeoButton(
          label: blocked ? 'Update dulu' : (busy ? busyLabel : idleLabel),
          icon: blocked
              ? Icons.system_update_alt
              : (busy ? null : idleIcon),
          filled: !blocked,
          expand: expand,
          small: small,
          busy: busy,
          color: blocked ? (dark ? ZavColors.darkMuted : ZavColors.muted) : null,
          onTap: blocked ? onBlocked : (busy ? null : onDownload),
        );
      },
    );
  }
}

class _NeoButtonState extends State<NeoButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final line = dark ? ZavColors.darkInk : ZavColors.ink;
    final fill = widget.color ??
        (widget.filled ? ZavColors.accent : (dark ? ZavColors.darkCard : ZavColors.card));
    final fg = widget.textColor ??
        (widget.filled ? ZavColors.accentFg : (dark ? ZavColors.darkInk : ZavColors.ink));
    final enabled = widget.onTap != null && !widget.busy;
    final pressed = _down && enabled;
    final shift = pressed ? const Offset(3, 3) : Offset.zero;

    final content = Row(
      mainAxisSize: widget.expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (widget.busy)
          SizedBox(
            width: widget.small ? 13 : 16,
            height: widget.small ? 13 : 16,
            child: CircularProgressIndicator(strokeWidth: 2, color: fg),
          )
        else if (widget.icon != null)
          Icon(widget.icon, size: widget.small ? 15 : 18, color: fg),
        if (widget.icon != null || widget.busy) const SizedBox(width: 8),
        Text(
          widget.label.toUpperCase(),
          style: TextStyle(
            fontFamily: 'DMMono',
            fontWeight: FontWeight.w500,
            letterSpacing: 0.5,
            fontSize: widget.small ? 11.5 : 13,
            color: fg,
          ),
        ),
      ],
    );

    return Opacity(
      opacity: enabled ? 1 : 0.55,
      child: GestureDetector(
        onTap: enabled ? widget.onTap : null,
        onTapDown: enabled ? (_) => setState(() => _down = true) : null,
        onTapUp: enabled ? (_) => setState(() => _down = false) : null,
        onTapCancel: enabled ? () => setState(() => _down = false) : null,
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 90),
          curve: Curves.easeOut,
          transform: Matrix4.translationValues(shift.dx, shift.dy, 0),
          padding: EdgeInsets.symmetric(
              horizontal: widget.small ? 12 : 16, vertical: widget.small ? 9 : 13),
          decoration: BoxDecoration(
            color: fill,
            border: Border.all(color: line, width: 2),
            boxShadow: enabled
                ? [
                    BoxShadow(
                      color: line,
                      offset: pressed
                          ? const Offset(1, 1)
                          : ZavTheme.shadowBtn,
                      blurRadius: 0,
                    ),
                  ]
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

/// The page header bar — logo, title left, actions right.
class NeoHeader extends StatelessWidget {
  const NeoHeader({
    super.key,
    this.title = 'ZaveDown',
    this.actions = const [],
    this.showLogo = true,
  });
  final String title;
  final List<Widget> actions;
  final bool showLogo;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final line = dark ? ZavColors.darkInk : ZavColors.ink;
    final fill = dark ? ZavColors.darkCard : ZavColors.card;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
      decoration: BoxDecoration(
        color: fill,
        border: Border(bottom: BorderSide(color: line, width: 2)),
      ),
      child: Row(
        children: [
          if (showLogo) ...[
            const ZavLogo(height: 26),
            const SizedBox(width: 9),
          ],
          Flexible(
            child: Text(
              title.toUpperCase(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'Anton',
                fontSize: 19,
                letterSpacing: 0.8,
                color: dark ? ZavColors.darkInk : ZavColors.ink,
              ),
            ),
          ),
          const Spacer(),
          ...actions,
        ],
      ),
    );
  }
}

class IconSquare extends StatefulWidget {
  const IconSquare({super.key, required this.icon, this.onTap, this.color, this.badge});
  final IconData icon;
  final VoidCallback? onTap;
  final Color? color;

  /// When set and > 0, a small accent square with the count sits top-right.
  final int? badge;

  @override
  State<IconSquare> createState() => _IconSquareState();
}

class _IconSquareState extends State<IconSquare> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final line = dark ? ZavColors.darkInk : ZavColors.ink;
    final shift = _down ? const Offset(2, 2) : Offset.zero;

    final box = AnimatedContainer(
      duration: const Duration(milliseconds: 90),
      curve: Curves.easeOut,
      width: 34,
      height: 34,
      margin: const EdgeInsets.only(left: 6),
      transform: Matrix4.translationValues(shift.dx, shift.dy, 0),
      decoration: BoxDecoration(
        color: widget.color ?? Colors.transparent,
        border: Border.all(color: line, width: 2),
      ),
      child: Icon(widget.icon,
          size: 17, color: dark ? ZavColors.darkInk : ZavColors.ink),
    );

    final count = widget.badge ?? 0;
    return GestureDetector(
      onTap: widget.onTap,
      onTapDown: widget.onTap == null ? null : (_) => setState(() => _down = true),
      onTapUp: widget.onTap == null ? null : (_) => setState(() => _down = false),
      onTapCancel:
          widget.onTap == null ? null : () => setState(() => _down = false),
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

/// Salin ke clipboard + konfirmasi singkat.
Future<void> zavCopy(BuildContext context, String text, {String? toast}) async {
  await Clipboard.setData(ClipboardData(text: text));
  if (context.mounted) zavToast(context, toast ?? 'Disalin ke clipboard');
}
