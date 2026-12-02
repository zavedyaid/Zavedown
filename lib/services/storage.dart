import 'dart:io';

import 'package:flutter/services.dart';

/// Folder simpan publik: `/storage/emulated/0/Download/ZaveDown`.
///
/// Android 11+ butuh izin "akses semua file" (MANAGE_EXTERNAL_STORAGE); Android
/// 10 ke bawah cukup WRITE_EXTERNAL_STORAGE. Permintaannya dikerjakan di
/// MainActivity: kalau izin belum ada, layar Settings dibuka dan method ini
/// mengembalikan null — pemanggil jatuh ke folder app-private supaya unduhan
/// tidak pernah gagal total.
class PublicStorage {
  const PublicStorage._();

  static const _channel = MethodChannel('id.zavedya.zavedown/storage');

  /// True setelah Android membuka layar izin; UI bisa menampilkan petunjuk.
  static bool permissionAsked = false;

  /// [prompt] = boleh membuka layar izin kalau belum diizinkan. Unduhan
  /// memakai prompt hanya sekali (supaya tidak menusuk tiap file); tombol di
  /// Pengaturan selalu prompt.
  static Future<Directory?> downloadsDir({bool prompt = false}) async {
    try {
      final path = await _channel.invokeMethod<String>('downloadsDir', {
        'prompt': prompt,
      });
      if (path == null || path.isEmpty) return null;
      final dir = Directory(path);
      if (!await dir.exists()) await dir.create(recursive: true);
      return dir;
    } on PlatformException catch (e) {
      if (e.code == 'permission') permissionAsked = true;
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  static Future<void> openSettings() async {
    try {
      await _channel.invokeMethod('openAllFilesSettings');
    } catch (_) {
      // platform tanpa Settings (test/desktop): tidak ada yang bisa dibuka
    }
  }
}
