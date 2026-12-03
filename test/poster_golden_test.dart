import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zavedown/services/poster.dart';
import 'package:zavedown/widgets/poster.dart';

/// Golden test poster: bikin PNG poster beneran di kanvas uji, supaya layout
/// kartu (dan rasio kanvas 9:16 / 1:1 / 4:5) bisa dicek tanpa HP.
Future<void> _loadFonts() async {
  for (final entry in {
    'Anton': 'assets/fonts/Anton-Regular.ttf',
    'DMMono': 'assets/fonts/DMMono-Regular.ttf',
  }.entries) {
    final loader = FontLoader(entry.key)..addFont(rootBundle.load(entry.value));
    await loader.load();
  }
}

/// Foto uji: gradien ungu + lingkaran, dibuat lewat canvas.
Future<Uint8List> _testPhoto(int w, int h) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final paint = Paint()
    ..shader = ui.Gradient.linear(
      Offset.zero,
      Offset(w.toDouble(), h.toDouble()),
      const [Color(0xFF232538), Color(0xFF8E5CF7)],
    );
  canvas.drawRect(Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), paint);
  canvas.drawCircle(
    Offset(w * 0.5, h * 0.42),
    w * 0.22,
    Paint()..color = const Color(0x33FFFFFF),
  );
  final image = await recorder.endRecording().toImage(w, h);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}

List<PosterTrack> _tracks() => [
      PosterTrack(query: 'blank space', title: 'Blank Space', artist: 'Taylor Swift', duration: 231),
      PosterTrack(query: 'raimu', title: 'Raimu', artist: 'Laode Iqro', duration: 200),
      PosterTrack(query: 'about you', title: 'About You', artist: 'The 1975', duration: 290),
      PosterTrack(query: 'good life', title: 'Good Life', artist: 'G-Eazy', duration: 213),
    ];

void main() {
  setUpAll(_loadFonts);

  // Kanvas uji diperkecil (540 px sisi pendek) supaya test cepat; layout-nya
  // sama karena semua ukuran diskalakan dari 1080x1920.
  const cases = <String, PosterCanvas>{
    'poster_1x1': PosterCanvas(540, 540),
    'poster_9x16': PosterCanvas(540, 960),
    'poster_4x5': PosterCanvas(540, 675),
  };

  for (final entry in cases.entries) {
    testWidgets('golden ${entry.key}', (tester) async {
      final canvas = entry.value;
      tester.view.physicalSize = Size(canvas.width + 20, canvas.height + 20);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final photo = await tester.runAsync(
        () => _testPhoto(canvas.width, canvas.height),
      );
      final key = GlobalKey();

      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: RepaintBoundary(
              key: key,
              child: PosterComposer(
                photo: photo!,
                tracks: _tracks(),
                canvas: canvas,
              ),
            ),
          ),
        ),
      );

      // Image.memory butuh decode beneran — kasih kesempatan, lalu pump sekali.
      await tester.runAsync(() async {
        await precacheImage(
          MemoryImage(photo),
          tester.element(find.byType(PosterComposer)),
        );
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();

      await expectLater(
        find.byKey(key),
        matchesGoldenFile('goldens/${entry.key}.png'),
      );
    });
  }
}
