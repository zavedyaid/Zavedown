import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../core/ui.dart';
import '../services/config.dart';
import '../services/updater.dart';

/// Checks for a newer release and, when one exists, walks the user through
/// download -> install. Called automatically on launch (silent unless there is
/// an update) and from Settings ("Periksa update", always gives feedback).
Future<void> checkAndPromptUpdate(
  BuildContext context,
  AppConfig config, {
  bool manual = false,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  UpdateInfo? info;
  try {
    info = await Updater.check();
    await config.markUpdateChecked();
  } catch (e) {
    debugPrint('ZaveDown: update check failed -> $e');
    if (manual) {
      messenger.showSnackBar(SnackBar(content: Text(e.toString())));
    }
    return;
  }
  debugPrint(
    'ZaveDown: update check -> published=${info?.versionName} '
    'code=${info?.versionCodeForThisDevice} abi=${Updater.deviceAbi} '
    'installed=${await Updater.installedVersionCode()}',
  );

  // Publishing the result closes (or opens) the media-download gate for the
  // whole app before any dialog is shown.
  updateGate.value = info;

  if (!context.mounted) return;
  if (info == null) {
    if (manual) {
      final v = await Updater.installedVersionName();
      final code = await Updater.installedVersionCode();
      messenger.showSnackBar(
        SnackBar(content: Text('ZaveDown v$v ($code) sudah versi terbaru')),
      );
    }
    return;
  }

  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => UpdateDialog(info: info!),
  );
}

/// Public so widget tests can render it without a live update check.
class UpdateDialog extends StatefulWidget {
  const UpdateDialog({super.key, required this.info});
  final UpdateInfo info;

  @override
  State<UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<UpdateDialog> {
  bool _busy = false;
  double _progress = 0;
  String? _error;

  /// "Mengunduh patch 2,1 MB" / "Memasang patch" while the update runs.
  String? _stage;

  /// Bytes this install will actually pull: the delta when one applies.
  int get _bytes => widget.info.bytesFor(Updater.installedCode);

  /// True when the update is a bsdiff delta from the installed build.
  bool get _isPatch => widget.info.patchApplies(Updater.installedCode);

  /// `2,1 MB` / empty when the manifest carries no size.
  String get _size => Updater.formatBytes(_bytes);

  /// A UI-only patch is a couple of MB; say so out loud so nobody assumes the
  /// popup means another 20 MB download.
  bool get _small => _bytes > 0 && _bytes <= 12 * 1024 * 1024;

  String get _abi => Updater.deviceAbi.isEmpty ? 'universal' : Updater.deviceAbi;

  /// Says how big the download is AND which ABI it is for: "±19,2 MB untuk
  /// arm64-v8a" is what the user actually pulls, not the full multi-ABI APK.
  String get _body {
    final v = widget.info.versionName;
    final size = _size;
    if (_isPatch && size.isNotEmpty) {
      return 'Versi baru v$v sudah rilis. Yang berubah cuma sebagian kecil, jadi '
          'unduhannya cuma patch ±$size untuk $_abi — bukan APK penuh, dan '
          'langsung terpasang dari dalam app.';
    }
    if (size.isEmpty) {
      return 'Versi baru v$v sudah rilis. Unduh dan pasang langsung di app ini — '
          'yang ke-download cuma versi buat HP kamu.';
    }
    if (_small) {
      return 'Versi baru v$v sudah rilis dan ini update kecil — unduhannya cuma '
          '±$size untuk $_abi, langsung di app ini tanpa buka browser.';
    }
    if (_abi == 'universal') {
      return 'Versi baru v$v sudah rilis. Tipe HP ini belum kebaca, jadi yang '
          'ke-download APK penuh ±$size — cuma sekali ini, update berikutnya '
          'balik kecil.';
    }
    return 'Versi baru v$v sudah rilis. Yang ke-download cuma paket $_abi sebesar '
        '±$size — bukan APK penuh buat semua HP.';
  }

  /// Commit subjects can be long; one trimmed line each keeps it compact.
  String _short(String note) {
    final t = note.trim();
    return t.length <= 62 ? t : '${t.substring(0, 61).trimRight()}…';
  }

  Future<void> _start() async {
    setState(() {
      _busy = true;
      _error = null;
      _progress = 0;
    });
    try {
      final file = await Updater.fetchUpdate(
        widget.info,
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        },
        onStage: (stage) {
          if (mounted) setState(() => _stage = stage);
        },
      );
      if (!mounted) return;
      await Updater.install(file);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final line = dark ? ZavColors.darkInk : ZavColors.ink;
    final sub = dark ? const Color(0xFFB4B4B8) : ZavColors.mutedFg;

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(20),
      child: NeoCard(
        padding: const EdgeInsets.all(18),
        // Five labelled changes plus the tags and the buttons do not fit on a
        // short screen (or one in landscape); scroll instead of clipping.
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.72,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('UPDATE TERSEDIA',
                    style: TextStyle(
                        fontFamily: 'Anton',
                        fontSize: 22,
                        letterSpacing: 0.6,
                        color: line)),
                const SizedBox(height: 10),
                Text(
                  _body,
                  style: TextStyle(fontFamily: 'DMMono', fontSize: 12, height: 1.5, color: sub),
                ),
                if (widget.info.changes.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  for (final change in widget.info.changes.take(5))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 5),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _KindTag(kind: change.kind),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              _short(change.text),
                              style: TextStyle(
                                fontFamily: 'DMMono',
                                fontSize: 11,
                                height: 1.35,
                                color: sub,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    NeoTag(label: _abi, icon: Icons.memory),
                    if (_size.isNotEmpty)
                      NeoTag(label: 'unduh ±$_size', icon: Icons.download),
                    NeoTag(
                      label: _small ? 'update kecil' : 'unduh di app',
                      icon: Icons.speed,
                    ),
                  ],
                ),
                if (_busy) ...[
                  const SizedBox(height: 16),
                  ClipRRect(
                    borderRadius: BorderRadius.zero,
                    child: LinearProgressIndicator(
                      value: _progress == 0 ? null : _progress,
                      minHeight: 10,
                      backgroundColor: dark ? ZavColors.darkMuted : ZavColors.muted,
                      color: ZavColors.accent,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _progress == 0
                        ? (_stage ?? 'Mengunduh…')
                        : '${_stage ?? 'Mengunduh'} — '
                            '${(_progress * 100).toStringAsFixed(0)}%',
                    style: const TextStyle(fontFamily: 'DMMono', fontSize: 11),
                  ),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!,
                      style: const TextStyle(
                          fontFamily: 'DMMono', fontSize: 11, height: 1.4, color: ZavColors.accent)),
                ],
                const SizedBox(height: 18),
                // Wrap, not Row: the download button carries the size in its
                // label, and on a 360 dp screen both buttons no longer fit on
                // one line — wrapping beats a clipped primary action.
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.spaceBetween,
                  children: [
                    NeoButton(
                      label: 'Nanti',
                      small: true,
                      onTap: _busy ? null : () => Navigator.of(context).pop(),
                    ),
                    NeoButton(
                      label: _error == null
                          ? (_size.isEmpty
                              ? 'Unduh & Pasang'
                              : (_isPatch ? 'Update ±$_size' : 'Unduh ±$_size'))
                          : 'Coba lagi',
                      icon: Icons.system_update_alt,
                      filled: true,
                      small: true,
                      busy: _busy,
                      onTap: _busy ? null : _start,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Uppercase mini-label in front of a release-note line, colour-coded by the
/// part of the app it touches, so the list reads as TAMPILAN / API / FIX at a
/// glance instead of a wall of commit titles.
class _KindTag extends StatelessWidget {
  const _KindTag({required this.kind});
  final UpdateKind kind;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final color = switch (kind) {
      UpdateKind.tampilan => dark ? ZavColors.accentDark : ZavColors.accent,
      UpdateKind.api => dark ? ZavColors.brandLight : ZavColors.brandDark,
      UpdateKind.fitur => ZavColors.ok,
      UpdateKind.fix => ZavColors.warn,
      UpdateKind.internal => dark ? const Color(0xFFB4B4B8) : ZavColors.mutedFg,
    };
    return Container(
      margin: const EdgeInsets.only(top: 2),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
      decoration: BoxDecoration(border: Border.all(color: color, width: 1.5)),
      child: Text(
        kind.label,
        style: TextStyle(
          fontFamily: 'DMMono',
          fontSize: 8.5,
          height: 1.2,
          letterSpacing: 0.5,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}
