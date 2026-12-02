import 'package:flutter_test/flutter_test.dart';
import 'package:zavedown/services/downloader.dart';

void main() {
  // The download card shows the same read-out as the APK updater: how much is
  // left, and how fast it is going.
  test('progress reports percent, size and speed', () {
    const p = DownloadProgress(1572864, 5242880, speed: 3250585);

    expect(p.percent, 30);
    expect(p.sizeLine, '1.5 MB / 5.0 MB');
    expect(p.speedLabel, '3.1 MB/s');
    expect(p.detailLine, '30%  ·  1.5 MB / 5.0 MB  ·  3.1 MB/s');
    expect(p.fraction, closeTo(0.3, 1e-9));
  });

  test('speed is omitted until it has been measured', () {
    const p = DownloadProgress(1024, 0);

    expect(p.speedLabel, isEmpty);
    expect(p.detailLine, '1.0 KB');
    expect(p.fraction, isNull);
  });
}
