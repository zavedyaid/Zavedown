import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:zavedown/services/hd_photo.dart';

/// HD foto: 400x300 -> 800x600 (2x) dan hasilnya JPEG yang valid.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('upscale foto 2x', () async {
    // Foto uji 400x300 (gradien + kotak putih), disimpan sebagai JPEG.
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, 400, 300),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset.zero,
          const Offset(400, 300),
          const [Color(0xFF102030), Color(0xFFE0A040)],
        ),
    );
    canvas.drawRect(const Rect.fromLTWH(120, 90, 160, 120), Paint()..color = Colors.white);
    final image = await recorder.endRecording().toImage(400, 300);
    final raw = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();

    final jpg = img.encodeJpg(img.decodePng(raw!.buffer.asUint8List())!, quality: 92);
    final out = enhancePhotoBytes(Uint8List.fromList(jpg));

    expect(out.sourceWidth, 400);
    expect(out.sourceHeight, 300);
    expect(out.width, 800);
    expect(out.height, 600);

    final decoded = img.decodeJpg(out.bytes);
    expect(decoded, isNotNull);
    expect(decoded!.width, 800);
    expect(decoded.height, 600);
    expect(out.bytes.length, greaterThan(2000));
  });
}
