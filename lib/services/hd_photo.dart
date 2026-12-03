import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

/// Hasil HD foto: JPEG hasil upscale + ukuran sebelum/sesudah.
class HdPhoto {
  const HdPhoto({
    required this.bytes,
    required this.width,
    required this.height,
    required this.sourceWidth,
    required this.sourceHeight,
  });

  final Uint8List bytes;
  final int width;
  final int height;
  final int sourceWidth;
  final int sourceHeight;

  String get label => '$sourceWidth×$sourceHeight → $width×$height';
}

/// Upscale foto 2× (maks 2560 px sisi panjang), lalu dipertajam + kontras /
/// saturasi dinaikin — filter yang sama dengan yang dipakai server buat video
/// (`scale lanczos, unsharp, eq`), tapi jalan sendiri di HP.
///
/// Dikerjakan di isolate biar UI tidak nge-lag.
Future<HdPhoto> upscalePhoto(String path, {int maxSide = 2560}) async {
  final bytes = await File(path).readAsBytes();
  return compute(_enhance, <String, Object>{'bytes': bytes, 'maxSide': maxSide});
}

HdPhoto _enhance(Map<String, Object> args) => enhancePhotoBytes(
      args['bytes']! as Uint8List,
      maxSide: args['maxSide']! as int,
    );

/// Bagian sinkron (tanpa isolate) — dipakai `compute` dan bisa dites langsung.
HdPhoto enhancePhotoBytes(Uint8List bytes, {int maxSide = 2560}) {
  final src = img.decodeImage(bytes);
  if (src == null) throw 'File ini bukan gambar yang bisa dibaca.';

  final longSide = src.width > src.height ? src.width : src.height;
  final factor = longSide * 2 <= maxSide ? 2.0 : (maxSide / longSide).clamp(1.0, 2.0);
  final w = (src.width * factor).round();
  final h = (src.height * factor).round();

  var out = img.copyResize(
    src,
    width: w,
    height: h,
    interpolation: img.Interpolation.cubic,
  );
  // Pertajam tepi (unsharp ringan): kernel 3x3 dengan pusat lebih terang.
  out = img.convolution(
    out,
    filter: const [0, -0.4, 0, -0.4, 2.6, -0.4, 0, -0.4, 0],
  );
  out = img.adjustColor(out, contrast: 1.06, saturation: 1.10);
  final jpg = Uint8List.fromList(img.encodeJpg(out, quality: 93));

  return HdPhoto(
    bytes: jpg,
    width: w,
    height: h,
    sourceWidth: src.width,
    sourceHeight: src.height,
  );
}
