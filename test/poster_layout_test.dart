import 'package:flutter_test/flutter_test.dart';
import 'package:zavedown/services/poster.dart';
import 'package:zavedown/widgets/poster.dart';

/// Poster: kanvas harus ikut rasio foto, dan ukuran kartu ikut kanvas.
/// (Render visualnya dicek manual lewat golden lokal — golden PNG tidak
/// di-commit karena anti-aliasing/font beda antar mesin bikin CI merah.)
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
}
