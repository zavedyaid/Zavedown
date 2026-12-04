import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zavedown/services/poster.dart';
import 'package:zavedown/widgets/poster.dart';

/// PNG 1x1 valid: cukup buat `Image.memory`, tanpa file di disk.
final _redPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/'
  'iZk9HQAAAABJRU5ErkJggg==',
);

/// Salinan terpisah untuk karakter, supaya bisa dibedakan dari foto lewat
/// identitas byte-nya (foto dan karakter sama-sama `Positioned` berisi `Image`).
final _characterPng = Uint8List.fromList(_redPng);

/// Urutan tumpuk kartu vs karakter: default kartu di belakang karakter, tapi
/// bisa dibalik lewat `cardsOnTop`.
Future<List<Widget>> _stackChildren(
  WidgetTester tester, {
  required bool cardsOnTop,
}) async {
  await tester.pumpWidget(MaterialApp(
    home: PosterComposer(
      photo: _redPng,
      character: _characterPng,
      tracks: const [],
      canvas: const PosterCanvas(1080, 1920),
      cardsOnTop: cardsOnTop,
      darken: 0,
    ),
  ));
  // Stack terluar poster (foto + 4 kartu + karakter).
  return tester.widget<Stack>(find.byType(Stack).first).children;
}

bool _isCharacter(Widget w) {
  if (w is! Positioned || w.child is! Image) return false;
  final image = (w.child as Image).image;
  return image is MemoryImage && identical(image.bytes, _characterPng);
}

void main() {
  test('kanvas ikut rasio sumber', () {
    expect(PosterCanvas.forRatio(9 / 16).width, 1080);
    expect(PosterCanvas.forRatio(9 / 16).height, 1920);
    expect(PosterCanvas.forRatio(9 / 16).label, '9:16');

    expect(PosterCanvas.forRatio(1).width, 1080);
    expect(PosterCanvas.forRatio(1).height, 1080);
    expect(PosterCanvas.forRatio(1).label, '1:1');

    expect(PosterCanvas.forRatio(4 / 5).width, 1080);
    expect(PosterCanvas.forRatio(4 / 5).height, 1350);
    expect(PosterCanvas.forRatio(4 / 5).label, '4:5');

    expect(PosterCanvas.forRatio(16 / 9).width, 1920);
    expect(PosterCanvas.forRatio(16 / 9).height, 1080);
    expect(PosterCanvas.forRatio(16 / 9).label, '16:9');

    // 3:4 dan potret ekstrem (9:21) tetap dihitung, tidak melebihi 1920.
    expect(PosterCanvas.forRatio(3 / 4).label, '3:4');
    final tall = PosterCanvas.forRatio(9 / 21);
    expect(tall.height, 1920);
    expect(tall.width, lessThan(1080));
  });

  test('kartu diskalakan dari kanvas', () {
    expect(PosterCanvas(1080, 1920).k, closeTo(1, 0.0001));
    // 1:1 memakai tinggi sebagai pembatas -> kartu lebih kecil dari 9:16.
    expect(PosterCanvas(1080, 1080).k, closeTo(1080 / 1920, 0.0001));
    final square = PosterCanvas(1080, 1080);
    expect(420 * square.k, lessThan(420));
    // 2 baris kartu masih muat di dalam kanvas.
    expect(700 * square.k * 2, lessThan(square.height));
  });

  test('posisi kartu ada di dalam kanvas', () {
    for (final pose in posterPoses) {
      expect(pose.fx, inInclusiveRange(0.1, 0.9));
      expect(pose.fy, inInclusiveRange(0.1, 0.9));
    }
  });

  test('format waktu kartu', () {
    expect(fmtTime(0), '0:00');
    expect(fmtTime(205), '3:25');
    expect(fmtTime(-5), '0:00');
  });

  testWidgets('kartu di belakang karakter secara default', (tester) async {
    final children = await _stackChildren(tester, cardsOnTop: false);

    // Stack menggambar anak terakhir paling atas: foto, 4 kartu, lalu
    // karakter — jadi orangnya menimpa kartu.
    expect(children, hasLength(6));
    expect(_isCharacter(children.last), isTrue);
    expect(children.where(_isCharacter), hasLength(1));
  });

  testWidgets('cardsOnTop membalik urutan: kartu di depan karakter',
      (tester) async {
    final children = await _stackChildren(tester, cardsOnTop: true);

    // Karakter digambar duluan, kartu di atasnya.
    expect(children, hasLength(6));
    expect(_isCharacter(children[1]), isTrue);
    expect(_isCharacter(children.last), isFalse);
  });
}
