import 'dart:io';

import 'package:flutter/services.dart';

/// Status izin simpan menurut Android.
class StoragePermission {
  const StoragePermission({
    required this.granted,
    required this.viaSettings,
    required this.sdk,
  });

  final bool granted;

  /// Android 11+ tidak punya dialog runtime — izin cuma bisa lewat Settings.
  final bool viaSettings;

  final int sdk;
}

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

  /// Hasil cek terakhir (null = belum pernah dicek).
  static bool? _granted;

  static bool get granted => _granted ?? false;

  /// Cek izin tanpa memunculkan apa pun. Dipakai saat app baru dibuka.
  static Future<StoragePermission> status() async {
    try {
      final res = await _channel.invokeMapMethod<String, dynamic>('storageStatus');
      final granted = res?['granted'] == true;
      _granted = granted;
      return StoragePermission(
        granted: granted,
        viaSettings: res?['viaSettings'] == true,
        sdk: (res?['sdk'] as num?)?.toInt() ?? 0,
      );
    } on MissingPluginException {
      // Test / desktop: tidak ada izin yang perlu diminta.
      return const StoragePermission(granted: true, viaSettings: false, sdk: 0);
    } catch (_) {
      return StoragePermission(granted: _granted ?? false, viaSettings: true, sdk: 0);
    }
  }

  /// Minta izin: dialog sistem di Android 6–10, layar Settings di Android 11+.
  /// Android 11+ tidak menunggu jawaban (user harus kembali sendiri), jadi
  /// pemanggil mengecek ulang lewat [status] saat app resume.
  static Future<StoragePermission> request() async {
    try {
      await _channel.invokeMethod('requestPermissions');
    } on MissingPluginException {
      // abaikan
    } catch (_) {
      // abaikan
    }
    return status();
  }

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
      _granted = true;
      return dir;
    } on PlatformException catch (e) {
      if (e.code == 'permission') permissionAsked = true;
      _granted = false;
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
