import 'dart:io';

import 'package:image/image.dart' as img;

/// Image work for the "Alat Gambar" screens: compress, convert JPG<->PNG and
/// build an animated GIF from photos already in the gallery. Everything runs
/// on-device with the pure-Dart `image` package; files are written next to the
/// source so they land in the same `Download/ZaveDown` folder.
class ImageOps {
  static const _maxGifFrames = 40;

  /// Resize (longest side <= [maxSide]) + JPEG re-encode.
  static Future<ProcessedImage> compress(
    File source, {
    int maxSide = 1920,
    int quality = 80,
  }) async {
    if (!await source.exists()) throw Exception('File tidak ditemukan');
    final decoded = img.decodeImage(await source.readAsBytes());
    if (decoded == null) throw Exception('Format gambar tidak dikenali');
    final resized = _resize(decoded, maxSide);
    final bytes = img.encodeJpg(resized, quality: quality.clamp(30, 95));
    final out = await _write(source, bytes, 'kompres', 'jpg');
    return ProcessedImage(
      file: out,
      beforeBytes: await source.length(),
      afterBytes: bytes.length,
      width: resized.width,
      height: resized.height,
    );
  }

  /// Convert to PNG (lossless) or JPEG.
  static Future<ProcessedImage> convert(
    File source, {
    required String format,
    int quality = 92,
  }) async {
    if (!await source.exists()) throw Exception('File tidak ditemukan');
    final decoded = img.decodeImage(await source.readAsBytes());
    if (decoded == null) throw Exception('Format gambar tidak dikenali');
    final isPng = format.toLowerCase() == 'png';
    final bytes = isPng
        ? img.encodePng(decoded)
        : img.encodeJpg(decoded, quality: quality.clamp(30, 95));
    final out = await _write(source, bytes, 'konversi', isPng ? 'png' : 'jpg');
    return ProcessedImage(
      file: out,
      beforeBytes: await source.length(),
      afterBytes: bytes.length,
      width: decoded.width,
      height: decoded.height,
    );
  }

  /// Animated GIF from [sources]; frames are downscaled so the file stays
  /// shareable (a full-resolution 20-photo GIF is tens of MB).
  static Future<ProcessedImage> gif(
    List<File> sources, {
    int delayMs = 200,
    int maxSide = 480,
  }) async {
    final files = sources.take(_maxGifFrames).toList();
    if (files.isEmpty) throw Exception('Pilih minimal satu foto');
    final encoder = img.GifEncoder(delay: (delayMs / 10).round().clamp(2, 200));
    var width = 0;
    var height = 0;
    for (final file in files) {
      if (!await file.exists()) continue;
      final decoded = img.decodeImage(await file.readAsBytes());
      if (decoded == null) continue;
      // GIF butuh kanvas yang sama: frame pertama menentukan ukuran, frame
      // berikutnya dipaksa ke dimensi itu (kalau tidak, GIF pecah).
      img.Image frame;
      if (width == 0 || height == 0) {
        frame = _resize(decoded, maxSide);
        width = frame.width;
        height = frame.height;
      } else {
        frame = img.copyResize(decoded, width: width, height: height,
            interpolation: img.Interpolation.average);
      }
      encoder.addFrame(frame);
    }
    if (width == 0 || height == 0) throw Exception('Tidak ada foto yang valid');
    final bytes = encoder.finish();
    if (bytes == null) throw Exception('Gagal membuat GIF');
    final dir = files.first.parent;
    final out = await _uniqueFile(dir, 'zavedown-gif', 'gif');
    await out.writeAsBytes(bytes, flush: true);
    var before = 0;
    for (final f in files) {
      try {
        before += await f.length();
      } catch (_) {}
    }
    return ProcessedImage(
      file: out,
      beforeBytes: before,
      afterBytes: bytes.length,
      width: width,
      height: height,
    );
  }

  /// Pixel dimensions, or null when the file is not a decodable image.
  static Future<(int, int)?> dimensions(File source) async {
    try {
      final decoded = img.decodeImage(await source.readAsBytes());
      if (decoded == null) return null;
      return (decoded.width, decoded.height);
    } catch (_) {
      return null;
    }
  }

  static img.Image _resize(img.Image source, int maxSide) {
    if (maxSide <= 0) return source;
    final longest =
        source.width > source.height ? source.width : source.height;
    if (longest <= maxSide) return source;
    final scale = maxSide / longest;
    return img.copyResize(
      source,
      width: (source.width * scale).round(),
      height: (source.height * scale).round(),
      interpolation: img.Interpolation.average,
    );
  }

  static Future<File> _write(
      File source, List<int> bytes, String tag, String ext) async {
    final base = _baseName(source.path).replaceAll(RegExp(r'\.(jpe?g|png|webp|gif)$', caseSensitive: false), '');
    final dir = source.parent;
    final out = await _uniqueFile(dir, '${_safe(base)}-$tag', ext);
    await out.writeAsBytes(bytes, flush: true);
    return out;
  }

  static String _baseName(String path) => path.split('/').last;

  static String _safe(String name) {
    final cleaned = name
        .replaceAll(RegExp(r'[\\/:*?"<>|]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return cleaned.isEmpty ? 'zavedown' : cleaned;
  }

  static Future<File> _uniqueFile(
      Directory dir, String base, String ext) async {
    var candidate = File('${dir.path}/$base.$ext');
    var n = 1;
    while (await candidate.exists()) {
      n++;
      candidate = File('${dir.path}/$base-$n.$ext');
    }
    return candidate;
  }
}

class ProcessedImage {
  const ProcessedImage({
    required this.file,
    required this.beforeBytes,
    required this.afterBytes,
    required this.width,
    required this.height,
  });

  final File file;
  final int beforeBytes;
  final int afterBytes;
  final int width;
  final int height;

  int get savedBytes => beforeBytes - afterBytes;
}
