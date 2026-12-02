import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';

/// bspatch (BSDIFF40) — the reference algorithm from bsdiff 4.3, in pure Dart.
///
/// Releases publish a per-ABI delta (~2 MB) next to the full APK (~20 MB). The
/// app rebuilds the new APK locally from the APK it is installed as, so a small
/// change costs a small download. `package:archive` already ships a bzip2
/// decoder (the slideshow ZIP uses it), so this needs no native code.
class BsPatch {
  static const _magic = 'BSDIFF40';

  /// The old file must be read/write-able at random offsets: the patch copies
  /// unchanged stretches straight out of it.
  static Future<void> apply({
    required File oldFile,
    required File patchFile,
    required File outFile,
  }) async {
    final raw = await patchFile.readAsBytes();
    if (raw.length < 32) throw const PatchError('patch terlalu pendek');
    final magic = latin1.decode(raw.sublist(0, 8));
    if (magic != _magic) throw PatchError('format patch tidak dikenal ($magic)');

    final ctrlLen = _offtin(raw, 8);
    final diffLen = _offtin(raw, 16);
    final newSize = _offtin(raw, 24);
    const headerEnd = 32;
    final diffStart = headerEnd + ctrlLen;
    final extraStart = diffStart + diffLen;
    if (ctrlLen < 0 || diffLen < 0 || extraStart > raw.length) {
      throw const PatchError('header patch rusak');
    }

    final ctrl = _inflate(Uint8List.sublistView(raw, headerEnd, diffStart));
    final diff = _inflate(Uint8List.sublistView(raw, diffStart, extraStart));
    final extra = _inflate(Uint8List.sublistView(raw, extraStart));

    final source = await oldFile.open(mode: FileMode.read);
    final oldLength = await source.length();
    final sink = outFile.openWrite();
    try {
      var ctrlPos = 0;
      var diffPos = 0;
      var extraPos = 0;
      var oldPos = 0;
      var written = 0;

      while (written < newSize) {
        if (ctrlPos + 24 > ctrl.length) {
          throw const PatchError('control block habis');
        }
        final x = _offtin(ctrl, ctrlPos);
        final y = _offtin(ctrl, ctrlPos + 8);
        final z = _offtin(ctrl, ctrlPos + 16);
        ctrlPos += 24;
        if (x < 0 || y < 0) throw const PatchError('control triple tidak valid');

        // diff segment: new[i] = diff[i] + old[oldPos + i]
        var left = x;
        while (left > 0) {
          final chunk = left < 65536 ? left : 65536;
          if (diffPos + chunk > diff.length) {
            throw const PatchError('patch terputus');
          }
          if (oldPos + chunk > oldLength) {
            throw PatchError('APK dasar lebih pendek dari patch ($oldPos + $chunk)');
          }
          await source.setPosition(oldPos);
          final oldChunk = await source.read(chunk);
          final out = Uint8List(chunk);
          for (var i = 0; i < chunk; i++) {
            out[i] = (diff[diffPos + i] + oldChunk[i]) & 0xFF;
          }
          sink.add(out);
          diffPos += chunk;
          oldPos += chunk;
          written += chunk;
          left -= chunk;
        }

        // extra segment: inserted bytes copied verbatim
        left = y;
        while (left > 0) {
          final chunk = left < 65536 ? left : 65536;
          if (extraPos + chunk > extra.length) {
            throw const PatchError('patch terputus');
          }
          sink.add(Uint8List.sublistView(extra, extraPos, extraPos + chunk));
          extraPos += chunk;
          written += chunk;
          left -= chunk;
        }

        oldPos += z;
      }
      await sink.flush();
    } finally {
      await sink.close();
      await source.close();
    }
  }

  /// bsdiff's `offtin()`: 7 low bytes are the magnitude, the top bit is the
  /// sign (not two's complement), so negative seek offsets come out right.
  static int _offtin(Uint8List b, int off) {
    var magnitude = b[off + 7] & 0x7F;
    for (var i = 6; i >= 0; i--) {
      magnitude = magnitude * 256 + b[off + i];
    }
    return (b[off + 7] & 0x80) != 0 ? -magnitude : magnitude;
  }

  static Uint8List _inflate(Uint8List bz2) {
    final out = BZip2Decoder().decodeBytes(bz2);
    return out is Uint8List ? out : Uint8List.fromList(out);
  }
}

class PatchError implements Exception {
  const PatchError(this.message);
  final String message;
  @override
  String toString() => message;
}
