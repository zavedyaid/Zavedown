import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:zavedown/services/backup.dart';
import 'package:zavedown/services/config.dart';
import 'package:zavedown/services/gallery_ops.dart';
import 'package:zavedown/services/history_store.dart';

HistoryRecord _record(String path,
        {String title = 'x',
        int bytes = 100,
        bool favorite = false,
        DateTime? at}) =>
    HistoryRecord(
      title: title,
      platform: 'tiktok',
      path: path,
      ext: path.split('.').last,
      bytes: bytes,
      savedAt: at ?? DateTime(2026, 12, 4, 10, 0),
      favorite: favorite,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('scan menemukan duplikat, file hilang, dan file besar', () async {
    final dir = await Directory.systemTemp.createTemp('zav-gal-');
    final a = File('${dir.path}/video.mp4')..writeAsBytesSync([1, 2, 3]);
    final b = File('${dir.path}/video-2.mp4')..writeAsBytesSync([1, 2, 3]);
    final big = File('${dir.path}/besar.mp4');
    big.writeAsBytesSync(List.filled(2048, 7));

    final scan = scanGallery([
      _record(a.path, title: 'video', bytes: 3),
      _record(b.path, title: 'video 2', bytes: 3),
      _record('${dir.path}/hilang.mp4', title: 'hilang', bytes: 50),
      _record(big.path, title: 'besar', bytes: 2048),
    ], largeBytes: 1024);

    expect(scan.duplicates.length, 1);
    expect(scan.duplicates.first.length, 2);
    expect(scan.missing.single.fileName, 'hilang.mp4');
    expect(scan.large.single.fileName, 'besar.mp4');
    expect(scan.reclaimableBytes, 53);
  });

  test('baseNameKey menyatukan salinan bernomor', () {
    expect(baseNameKey('video-2.mp4'), 'video.mp4');
    expect(baseNameKey('foto.PNG'), 'foto.png');
  });

  test('renamePreview mengisi token dan menjaga ekstensi', () {
    final record = _record('/x/foto.jpg', title: 'Foto');
    expect(renamePreview('zave-{n:3}-{name}', record, 7),
        'zave-007-foto.jpg');
    expect(renamePreview('{date}-{ext}', record, 1), '20261204-jpg.jpg');
    // Pola tanpa ekstensi tetap dapat ekstensi asli.
    expect(renamePreview('baru-{n}', record, 2), 'baru-2.jpg');
  });

  test('exportGallery memuat path dan sumber', () {
    final text = exportGallery([
      _record('/x/a.mp4', title: 'Klip'),
    ]);
    expect(text, contains('Klip'));
    expect(text, contains('/x/a.mp4'));
  });

  test('backup ekspor lalu pulihkan setelan dan favorit', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final history = HistoryStore(prefs);
    final config = await AppConfig.load();

    final path = '${Directory.systemTemp.path}/fav.mp4';
    await history.add(_record(path, title: 'Fav', bytes: 1024));

    await config.setDefaultQuality('hd');
    await config.setMaxParallel(3);
    await config.setAutoClipboard(false);
    await history.setFavorite(path, true);

    final text = AppBackup.export(config, history);
    expect(text, contains('"app": "zavedown"'));
    expect(text, contains(path));

    // Ubah semuanya, lalu pulihkan.
    await config.setDefaultQuality('audio');
    await config.setMaxParallel(1);
    await config.setAutoClipboard(true);
    await history.setFavorite(path, false);

    final (favorites, settings) =
        await AppBackup.restore(text, config, history);
    expect(settings, greaterThanOrEqualTo(3));
    expect(favorites, 1);
    expect(config.defaultQuality, 'hd');
    expect(config.maxParallel, 3);
    expect(config.autoClipboard, isFalse);
    expect(history.records.single.favorite, isTrue);
  });

  test('backup menolak teks yang bukan backup', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final history = HistoryStore(prefs);
    final config = await AppConfig.load();
    await expectLater(AppBackup.restore('{"foo":1}', config, history),
        throwsA(isA<Exception>()));
  });
}
