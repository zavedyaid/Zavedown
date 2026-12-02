import 'dart:io';

import 'package:flutter/services.dart';

import 'bs_patch.dart';

/// On-device APK delta patcher.
///
/// Releases publish a per-ABI bsdiff delta (~2 MB) next to the full APK
/// (~20 MB). Android hands us the APK this build was installed from
/// (`ApplicationInfo.sourceDir`); [BsPatch] rebuilds the new APK from it in pure
/// Dart — no native code, no extra dependency, and it is unit-tested on the host.
class ApkPatch {
  static const _channel = MethodChannel('id.zavedya.zavedown/update');

  /// Path of the installed APK, or null when the platform can't say (tests).
  static Future<String?> installedApkPath() async {
    try {
      final path = await _channel.invokeMethod<String>('baseApk');
      return (path == null || path.isEmpty) ? null : path;
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// Rebuilds [output] from [base] + [patch]. Throws [PatchError] on failure.
  static Future<String> apply({
    required String base,
    required String patch,
    required String output,
  }) async {
    final baseFile = File(base);
    final patchFile = File(patch);
    if (!await baseFile.exists()) {
      throw const PatchError('APK terpasang tidak ditemukan');
    }
    if (!await patchFile.exists() || await patchFile.length() == 0) {
      throw const PatchError('file patch kosong');
    }

    final out = File(output);
    if (await out.exists()) await out.delete();
    await BsPatch.apply(oldFile: baseFile, patchFile: patchFile, outFile: out);

    if (!await out.exists() || await out.length() < 1024) {
      throw const PatchError('hasil patch kosong');
    }
    return out.path;
  }
}

class PatchError implements Exception {
  const PatchError(this.message);
  final String message;
  @override
  String toString() => 'Gagal pasang patch: $message';
}
