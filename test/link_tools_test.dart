import 'package:flutter_test/flutter_test.dart';
import 'package:zavedown/services/link_tools.dart';

void main() {
  group('extractUrls', () {
    test('mengambil link dari teks bebas, membuang tanda baca & duplikat', () {
      const text = 'Cek ini https://youtu.be/abc?si=1, terus '
          '(https://www.tiktok.com/@a/video/9) dan https://youtu.be/abc?si=1.';
      final links = extractUrls(text);
      expect(links, [
        'https://youtu.be/abc?si=1',
        'https://www.tiktok.com/@a/video/9',
      ]);
    });

    test('mengabaikan teks tanpa skema', () {
      expect(extractUrls('youtube.com/watch?v=1 dan 12.34'), isEmpty);
      expect(extractUrls(''), isEmpty);
    });
  });

  group('cleanUrl', () {
    test('buang parameter pelacak, pertahankan id post', () {
      expect(
        cleanUrl('https://www.tiktok.com/@a/video/123'
            '?utm_source=copy&is_from_webapp=1&sender_device=pc'),
        'https://www.tiktok.com/@a/video/123',
      );
      expect(
        cleanUrl('https://youtu.be/abc?si=xyz&t=10'),
        'https://youtu.be/abc?t=10',
      );
    });

    test('link tanpa query tidak berubah', () {
      expect(cleanUrl('https://x.com/user/status/1'),
          'https://x.com/user/status/1');
      // Bukan URL: dikembalikan apa adanya supaya user tidak kehilangan teks.
      expect(cleanUrl('bukan link'), 'bukan link');
    });
  });

  group('platformOf / hostOf', () {
    test('mengenali platform populer dan subdomain', () {
      expect(platformOf('https://vt.tiktok.com/ZS123/'), 'TikTok');
      expect(platformOf('https://www.instagram.com/reel/x/'), 'Instagram');
      expect(platformOf('https://m.youtube.com/watch?v=1'), 'YouTube');
      expect(platformOf('https://fb.watch/abc/'), 'Facebook');
      expect(platformOf('https://redd.it/abc'), 'Reddit');
      expect(platformOf('https://example.com/a.mp4'), 'Lainnya');
    });

    test('host tanpa www', () {
      expect(hostOf('https://www.tiktok.com/@a'), 'tiktok.com');
      expect(hostOf('bukan link'), '');
    });
  });

  group('ukuran & durasi', () {
    test('parseSizeLabel membaca satuan desimal & koma', () {
      expect(parseSizeLabel('1 KB'), 1024);
      expect(parseSizeLabel('1,5 MB'), (1.5 * 1024 * 1024).round());
      expect(parseSizeLabel('12.3 MB'), (12.3 * 1024 * 1024).round());
      expect(parseSizeLabel('?'), isNull);
      expect(parseSizeLabel(null), isNull);
    });

    test('estimateBytes & parseDuration', () {
      expect(parseDuration('1:23'), 83);
      expect(parseDuration('01:02:03'), 3723);
      expect(parseDuration('abc'), 0);
      expect(estimateBytes(60, 128), 60 * 128 * 125);
      expect(estimateBytes(0, 128), 0);
    });

    test('humanBytes', () {
      expect(humanBytes(0), '0 B');
      expect(humanBytes(1024), '1.0 KB');
      expect(humanBytes(1024 * 1024), '1.0 MB');
    });
  });

  group('safeFileName', () {
    test('membuang karakter terlarang dan menambah ekstensi', () {
      expect(safeFileName('a/b:c*?"<>|d', ext: 'mp4'), 'a b c d.mp4');
      expect(safeFileName('   ', ext: 'mp3'), 'zavedown.mp3');
      expect(safeFileName('.sembunyi.', ext: 'jpg'), 'sembunyi.jpg');
    });

    test('numberedName menambah akhiran sebelum ekstensi', () {
      expect(numberedName('a.mp4', 1), 'a.mp4');
      expect(numberedName('a.mp4', 2), 'a-2.mp4');
      expect(numberedName('tanpaext', 3), 'tanpaext-3');
    });
  });
}
