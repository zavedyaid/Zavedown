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
    builder: (_) => _UpdateDialog(info: info!),
  );
}

class _UpdateDialog extends StatefulWidget {
  const _UpdateDialog({required this.info});
  final UpdateInfo info;

  @override
  State<_UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<_UpdateDialog> {
  bool _busy = false;
  double _progress = 0;
  String? _error;

  /// `1,2 MB` or empty when the manifest carries no size.
  String get _size => widget.info.downloadSizeLabel;

  /// A UI-only patch is a couple of MB; say so out loud so nobody assumes the
  /// popup means another 50 MB download.
  bool get _small {
    final b = widget.info.downloadBytes;
    return b > 0 && b <= 12 * 1024 * 1024;
  }

  String get _body {
    final v = widget.info.versionName;
    final size = _size;
    if (size.isEmpty) {
      return 'Versi baru v$v sudah rilis. Unduh dan pasang langsung di app ini — '
          'yang ke-download cuma versi buat HP kamu.';
    }
    if (_small) {
      return 'Versi baru v$v sudah rilis dan ini update kecil — unduhannya cuma '
          '±$size, langsung di app ini tanpa buka browser. Selesai dalam '
          'hitungan detik, habis itu Android minta konfirmasi pasang.';
    }
    return 'Versi baru v$v sudah rilis. Unduh ±$size langsung di app ini — cuma '
        'versi buat HP kamu, bukan APK penuh.';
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
      final file = await Updater.download(
        widget.info,
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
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
            if (widget.info.notes.isNotEmpty) ...[
              const SizedBox(height: 8),
              for (final note in widget.info.notes.take(5))
                Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Text(
                    '• ${_short(note)}',
                    style: TextStyle(
                      fontFamily: 'DMMono',
                      fontSize: 11,
                      height: 1.35,
                      color: sub,
                    ),
                  ),
                ),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                NeoTag(
                  label: Updater.deviceAbi.isEmpty ? 'universal' : Updater.deviceAbi,
                  icon: Icons.memory,
                ),
                if (_size.isNotEmpty)
                  NeoTag(label: '±$_size', icon: Icons.download),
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
                    ? 'Mengunduh…'
                    : 'Mengunduh ${(_progress * 100).toStringAsFixed(0)}%',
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
            Row(
              children: [
                NeoButton(
                  label: 'Nanti',
                  small: true,
                  onTap: _busy ? null : () => Navigator.of(context).pop(),
                ),
                const Spacer(),
                NeoButton(
                  label: _error == null
                      ? (_size.isEmpty ? 'Unduh & Pasang' : 'Unduh ±$_size')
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
    );
  }
}
