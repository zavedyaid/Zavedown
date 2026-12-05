import 'package:flutter_test/flutter_test.dart';
import 'package:zavedown/services/lirik_vid.dart';

/// Jawaban asli `POST /lirikvid/api/find` (diringkas) untuk Bernadya —
/// server yang mencari lagu, mengunduh audio, dan mengambilkan liriknya.
const _findJson = {
  'code': 'DMBWFG',
  'name': 'Bernadya - Untungnya, Hidup Harus Tetap Berjalan.mp3',
  'duration': 183.672,
  'songTitle': 'Untungnya, Hidup Harus Tetap Berjalan',
  'artist': 'Bernadya',
  'thumbnail': 'https://i.ytimg.com/vi/HB8vftGxsIc/maxresdefault.jpg',
  'lyricsSource': 'lrclib',
  'synced': true,
  'lyrics': [
    {'t': 12.02, 'text': 'Persis setahun yang lalu'},
    {'t': 14.65, 'text': '  Ku dijauhkan dari yang tak ditakdirkan untukku '},
    {'t': 23.91, 'text': ''},
    {'t': 26.55, 'text': 'Yang kulakukan hanya menggerutu angkuh'},
  ],
};

void main() {
  group('LirikFound.fromJson', () {
    test('membaca sesi + lirik dari server, membuang baris kosong', () {
      final found = LirikFound.fromJson(_findJson);
      expect(found.code, 'DMBWFG');
      expect(found.title, 'Untungnya, Hidup Harus Tetap Berjalan');
      expect(found.artist, 'Bernadya');
      expect(found.duration, closeTo(183.67, 0.01));
      expect(found.lyricSource, 'lrclib');
      expect(found.synced, isTrue);
      expect(found.lines.length, 3);
      expect(found.lines[1].text,
          'Ku dijauhkan dari yang tak ditakdirkan untukku');
      expect(found.hasLyrics, isTrue);
    });

    test('lagu tanpa lirik tetap jadi sesi yang bisa dirender manual', () {
      final found = LirikFound.fromJson({
        'code': 'ABCD',
        'name': 'lagu.mp3',
        'duration': 120,
        'lyrics': <Object>[],
      });
      expect(found.hasLyrics, isFalse);
      expect(found.lyricSource, 'none');
      expect(found.title, 'lagu.mp3');
    });
  });

  group('window', () {
    const lines = [
      LirikLine(11.2, 'persis setahun yang lalu'),
      LirikLine(15.24, 'dari yang tak ditakdirkan'),
      LirikLine(25.0, 'untukku'),
    ];

    test('hanya baris di potongan, waktunya digeser ke 0', () {
      final out = LirikVid.window(lines, 12, 10);
      expect(out.map((l) => l.text).toList(), ['dari yang tak ditakdirkan']);
      expect(out.single.t, closeTo(3.24, 0.01));
    });

    test('baris tepat di batas akhir masih ikut', () {
      final out = LirikVid.window(lines, 15.24, 10);
      expect(out.length, 2);
      expect(out.first.t, closeTo(0, 0.01));
    });

    test('potongan yang isinya kosong tidak memaksa render', () {
      expect(LirikVid.window(lines, 40, 15), isEmpty);
    });
  });
}
