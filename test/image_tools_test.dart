import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'package:zavedown/services/image_ops.dart';

Future<File> _photo(Directory dir, String name, int w, int h) async {
  final image = img.Image(width: w, height: h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      image.setPixelRgb(x, y, x * 8 % 255, y * 8 % 255, 120);
    }
  }
  final file = File('${dir.path}/$name');
  await file.writeAsBytes(img.encodePng(image));
  return file;
}

void main() {
  test('kompres mengecilkan dimensi dan menulis file baru', () async {
    final dir = await Directory.systemTemp.createTemp('zav-img-');
    final source = await _photo(dir, 'foto.png', 800, 600);
    final out = await ImageOps.compress(source, maxSide: 400, quality: 60);
    expect(await out.file.exists(), isTrue);
    expect(out.file.path, endsWith('.jpg'));
    expect(out.width, 400);
    expect(out.height, 300);
    expect(out.beforeBytes, greaterThan(0));
    // PNG sintetis bisa lebih kecil dari JPEG kecil, jadi jangan bandingkan
    // ukuran; yang penting hasilnya file JPEG yang valid.
    expect(await out.file.length(), greaterThan(0));
  });

  test('konversi menulis PNG dengan dimensi sama', () async {
    final dir = await Directory.systemTemp.createTemp('zav-img-');
    final source = await _photo(dir, 'foto.jpg.png', 120, 90);
    final out = await ImageOps.convert(source, format: 'png');
    expect(out.file.path, endsWith('.png'));
    expect(out.width, 120);
    expect(out.height, 90);
    expect((await ImageOps.dimensions(out.file)), (120, 90));
  });

  test('gif menggabungkan beberapa foto', () async {
    final dir = await Directory.systemTemp.createTemp('zav-img-');
    final a = await _photo(dir, 'a.png', 200, 200);
    final b = await _photo(dir, 'b.png', 100, 100);
    final out = await ImageOps.gif([a, b], delayMs: 200, maxSide: 100);
    expect(out.file.path, endsWith('.gif'));
    expect(out.afterBytes, greaterThan(0));
    expect(out.width, 100);
    expect(out.height, 100);
  });

  test('dimensions null untuk file bukan gambar', () async {
    final dir = await Directory.systemTemp.createTemp('zav-img-');
    final file = File('${dir.path}/bukan.jpg');
    await file.writeAsString('halo');
    expect(await ImageOps.dimensions(file), isNull);
  });
}
