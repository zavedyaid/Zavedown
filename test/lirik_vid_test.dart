import 'package:flutter_test/flutter_test.dart';
import 'package:zavedown/services/lirik_vid.dart';

/// Potongan asli caption otomatis YouTube (`WEBVTT` dari Invidious) untuk video
/// lirik Bernadya — bentuknya bergulir: cue baru mengulang baris sebelumnya
/// sebelum menambah baris berikutnya.
const _vtt = '''WEBVTT
Kind: captions
Language: id

00:00:07.190 --> 00:00:11.190
[Musik]

00:00:11.200 --> 00:00:15.230
persis<00:00:11.880><c> setahun</c><00:00:12.759><c> yang</c><00:00:13.120><c> lalu</c>

00:00:15.230 --> 00:00:15.240
persis setahun yang lalu

00:00:15.240 --> 00:00:21.509
persis setahun yang lalu
dari<00:00:15.960><c> yang</c><00:00:16.199><c> tak</c><00:00:17.119><c> ditakdirkan</c>

00:00:21.509 --> 00:00:25.870
untukku<00:00:22.519><c> Yang</c><00:00:22.840><c> kuingat</c>
''';

void main() {
  group('parseWebVtt', () {
    test('membuang [Musik] dan baris gulir yang berulang', () {
      final lines = LirikVid.parseWebVtt(_vtt);
      expect(lines.map((l) => l.text).toList(), [
        'persis setahun yang lalu',
        'dari yang tak ditakdirkan',
        'untukku Yang kuingat',
      ]);
      expect(lines[0].t, closeTo(11.2, 0.01));
      expect(lines[1].t, closeTo(15.24, 0.01));
      expect(lines[2].t, closeTo(21.51, 0.01));
    });

    test('tag <c> dan entitas HTML dibersihkan', () {
      final lines = LirikVid.parseWebVtt('''
WEBVTT

00:00:01.000 --> 00:00:02.000
Tom &amp; Jerry<00:01.500><c> &#39;ok&#39;</c>
''');
      expect(lines.single.text, "Tom & Jerry 'ok'");
    });

    test('VTT tanpa cue menghasilkan daftar kosong', () {
      expect(LirikVid.parseWebVtt('WEBVTT\n\n'), isEmpty);
    });
  });

  group('parseLrc', () {
    test('mengambil waktu + teks, membuang metadata', () {
      final lines = LirikVid.parseLrc('''
[ar:Backstreet Boys]
[ti:Shape of My Heart]
[00:01.90] Now let me show you the shape of my heart
[00:05,25] Looking back on the things I've done
''');
      expect(lines.length, 2);
      expect(lines[0].t, closeTo(1.9, 0.01));
      expect(lines[0].text, 'Now let me show you the shape of my heart');
      expect(lines[1].t, closeTo(5.25, 0.01));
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
  });
}
