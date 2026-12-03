import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../core/ui.dart';
import '../services/config.dart';
import '../services/storage.dart';

/// Minta izin simpan begitu app dibuka, bukan pas mau menyimpan file.
///
/// Android 11+ tidak punya dialog izin untuk folder Download: satu-satunya
/// jalan adalah layar "Akses semua file" di Settings. Android 6–10 dapat
/// dialog runtime biasa. Karena Android 11+ tidak menunggu jawaban, hasilnya
/// dicek lagi saat app kembali aktif (lihat [HomeScreen]).
///
/// Mengembalikan status izin setelah dialog.
Future<bool> askStoragePermissionOnStart(
  BuildContext context,
  AppConfig config,
) async {
  final st = await PublicStorage.status();
  if (st.granted) {
    if (!config.storagePromptDone) await config.markStoragePromptDone();
    return true;
  }
  if (config.storagePromptDone) return false;
  if (!context.mounted) return false;

  final allow = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const _StoragePermissionDialog(),
  );
  // Ditandai sudah ditanya, baik diizinkan maupun "Nanti": tidak nagging tiap
  // buka app. Tombol "Izinkan akses file" di Pengaturan tetap bisa dipakai.
  await config.markStoragePromptDone();
  if (allow != true || !context.mounted) return false;

  await PublicStorage.request();
  final after = await PublicStorage.status();
  if (after.granted && context.mounted) {
    zavToast(context, 'Izin file aktif — hasil masuk Download/ZaveDown');
  }
  return after.granted;
}

/// Cek ulang izin setelah user kembali dari layar Settings.
Future<bool> recheckStoragePermission(BuildContext context) async {
  final st = await PublicStorage.status();
  if (st.granted && context.mounted) {
    zavToast(context, 'Izin file aktif — hasil masuk Download/ZaveDown');
  }
  return st.granted;
}

class _StoragePermissionDialog extends StatelessWidget {
  const _StoragePermissionDialog();

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final line = dark ? ZavColors.darkInk : ZavColors.ink;
    final sub = dark ? const Color(0xFFB4B4B8) : ZavColors.mutedFg;

    Widget step(String n, String text) => Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('$n. ',
                  style: TextStyle(
                      fontFamily: 'DMMono',
                      fontSize: 11,
                      height: 1.55,
                      color: line,
                      fontWeight: FontWeight.w600)),
              Expanded(
                child: Text(text,
                    style: TextStyle(
                        fontFamily: 'DMMono',
                        fontSize: 11,
                        height: 1.55,
                        color: sub)),
              ),
            ],
          ),
        );

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(22),
      child: NeoCard(
        padding: const EdgeInsets.all(18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: ZavColors.accent,
                    border: Border.all(color: line, width: 2),
                  ),
                  child: const Icon(Icons.folder_open,
                      size: 17, color: Colors.white),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text('IZIN PENYIMPANAN',
                      style: TextStyle(
                          fontFamily: 'Anton',
                          fontSize: 17,
                          letterSpacing: 0.5,
                          color: line)),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              'ZaveDown butuh izin file biar video dan foto tersimpan di '
              'folder Download/ZaveDown — bukan di folder tersembunyi yang '
              'susah dicari.',
              style: TextStyle(
                  fontFamily: 'DMMono', fontSize: 11.5, height: 1.6, color: sub),
            ),
            const SizedBox(height: 12),
            step('1', 'Tekan "Izinkan" di bawah.'),
            step('2',
                'Di layar berikutnya aktifkan "Izinkan pengelolaan semua file" '
                '(Android 11 ke atas), atau tekan "Izinkan" pada dialog yang '
                'muncul.'),
            step('3', 'Balik lagi ke ZaveDown — izin langsung kepakai.'),
            const SizedBox(height: 14),
            NeoButton(
              label: 'Izinkan',
              icon: Icons.check,
              filled: true,
              expand: true,
              onTap: () => Navigator.of(context).pop(true),
            ),
            const SizedBox(height: 8),
            NeoButton(
              label: 'Nanti',
              small: true,
              expand: true,
              onTap: () => Navigator.of(context).pop(false),
            ),
            const SizedBox(height: 6),
            Text(
              'Tanpa izin, unduhan tetap jalan tapi masuk folder internal app.',
              style: TextStyle(
                  fontFamily: 'DMMono', fontSize: 9.5, height: 1.5, color: sub),
            ),
          ],
        ),
      ),
    );
  }
}
