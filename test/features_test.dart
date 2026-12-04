import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:zavedown/models/media.dart';
import 'package:zavedown/services/download_manager.dart';
import 'package:zavedown/services/downloader.dart';
import 'package:zavedown/services/history_store.dart';

MediaResult _result(String title) => MediaResult(
      platform: 'tiktok',
      title: title,
      downloads: [
        DownloadOption(label: 'HD · watermark', url: 'https://x/wm', watermark: true),
        DownloadOption(label: 'HD · no watermark', url: 'https://x/clean', format: 'MP4'),
        DownloadOption(label: 'Audio', url: 'https://x/a.mp3', format: 'MP3'),
      ],
    );

/// Completes instantly and records the order options were fetched in.
class FakeDownloader extends FileDownloader {
  final List<String> order = [];

  @override
  Future<File> download(
    DownloadOption option,
    MediaResult result, {
    void Function(DownloadProgress)? onProgress,
    void Function(String)? onStage,
    bool Function()? shouldCancel,
  }) async {
    order.add(option.url);
    onProgress?.call(const DownloadProgress(3, 3));
    final file = File('${Directory.systemTemp.path}/zavedown-test-${order.length}.bin');
    await file.writeAsBytes([1, 2, 3]);
    return file;
  }
}

class FailingDownloader extends FileDownloader {
  @override
  Future<File> download(
    DownloadOption option,
    MediaResult result, {
    void Function(DownloadProgress)? onProgress,
    void Function(String)? onStage,
    bool Function()? shouldCancel,
  }) async {
    throw Exception('offline');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('bestOption prefers a clean video over watermark/audio', () {
    final picked = bestOption(_result('clip'));
    expect(picked.url, 'https://x/clean');
  });

  test('HistoryStore persists and caps records', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = HistoryStore(prefs);

    await store.add(HistoryRecord(
      title: 'a',
      platform: 'tiktok',
      path: '/x/a.mp4',
      ext: 'mp4',
      bytes: 1024,
      savedAt: DateTime.now(),
    ));
    await store.add(HistoryRecord(
      title: 'b',
      platform: 'tiktok',
      path: '/x/b.mp4',
      ext: 'mp4',
      bytes: 2048,
      savedAt: DateTime.now(),
    ));

    expect(store.records.length, 2);
    expect(store.records.first.title, 'b'); // newest first

    await store.remove('/x/b.mp4');
    expect(store.records.single.title, 'a');

    // reload from disk
    final reloaded = HistoryStore(prefs);
    expect(reloaded.records.single.title, 'a');
  });

  test('HistoryStore: favorit, total, dan deteksi duplikat', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = HistoryStore(prefs);

    await store.add(HistoryRecord(
      title: 'Video kucing',
      platform: 'tiktok',
      path: '/x/cat.mp4',
      ext: 'mp4',
      bytes: 4096,
      savedAt: DateTime.now(),
      sourceUrl: 'https://www.tiktok.com/@a/video/1?utm_source=share',
      author: 'kucinglucu',
    ));

    expect(store.hasSource('https://www.tiktok.com/@a/video/1'), isTrue);
    expect(store.hasSource('https://www.tiktok.com/@a/video/2'), isFalse);

    await store.toggleFavorite('/x/cat.mp4');
    expect(store.records.single.favorite, isTrue);
    expect(store.totals, (1, 4096));
    expect(store.records.single.haystack.contains('kucinglucu'), isTrue);

    // Favorit ikut tersimpan.
    final reloaded = HistoryStore(prefs);
    expect(reloaded.records.single.favorite, isTrue);
  });

  test('DownloadManager menyimpan jadwal dan memulihkannya setelah restart',
      () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final history = HistoryStore(prefs);
    final manager = DownloadManager(
      history: history,
      downloader: FakeDownloader(),
      prefs: prefs,
    );

    final at = DateTime.now().add(const Duration(hours: 2));
    manager.schedule(_result('nanti'), bestOption(_result('nanti')), at);
    expect(manager.activeCount, 1);
    expect(manager.tasks.single.isScheduled, isTrue);

    // "Restart": manager baru membaca antrian dari prefs.
    final restored = DownloadManager(
      history: history,
      downloader: FakeDownloader(),
      prefs: prefs,
    );
    await restored.restore();
    expect(restored.tasks.length, 1);
    expect(restored.tasks.single.title, 'nanti');
    expect(restored.tasks.single.isScheduled, isTrue);
  });

  test('DownloadManager runs the queue FIFO and records history', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final history = HistoryStore(prefs);
    final fake = FakeDownloader();
    final manager = DownloadManager(history: history, downloader: fake);

    manager.enqueue(_result('one'), bestOption(_result('one')));
    manager.enqueue(_result('two'), bestOption(_result('two')));
    manager.enqueue(_result('three'), bestOption(_result('three')));

    // Wait for the queue to drain.
    for (var i = 0; i < 50 && manager.activeCount > 0; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }

    expect(manager.activeCount, 0);
    expect(fake.order, ['https://x/clean', 'https://x/clean', 'https://x/clean']);
    expect(manager.tasks.map((t) => t.status).every((s) => s == TaskStatus.done), isTrue);
    expect(manager.tasks.map((t) => t.title).toList(), ['three', 'two', 'one']); // newest first
    expect(history.records.length, 3);
  });

  test('DownloadManager: jeda bertahan setelah restart', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final history = HistoryStore(prefs);
    final manager = DownloadManager(
      history: history,
      downloader: FakeDownloader(),
      prefs: prefs,
    );
    manager.pauseAll();
    expect(prefs.getBool('queue_paused'), isTrue);

    final restored = DownloadManager(
      history: history,
      downloader: FakeDownloader(),
      prefs: prefs,
    );
    await restored.restore();
    expect(restored.isPaused, isTrue);
  });

  test('DownloadManager: geser urutan task yang masih antri', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final history = HistoryStore(prefs);
    final manager = DownloadManager(
      history: history,
      downloader: FakeDownloader(),
      prefs: prefs,
    );
    manager.pauseAll();
    manager.enqueue(_result('one'), bestOption(_result('one')));
    manager.enqueue(_result('two'), bestOption(_result('two')));
    manager.enqueue(_result('three'), bestOption(_result('three')));

    List<String> order() =>
        manager.tasks.reversed.map((t) => t.title).toList();
    expect(order(), ['one', 'two', 'three']);

    final three = manager.tasks.first.id;
    expect(manager.shiftQueued(three, earlier: true), isTrue);
    expect(order(), ['one', 'three', 'two']);
    expect(manager.shiftQueued(three, earlier: true), isTrue);
    expect(order(), ['three', 'one', 'two']);
    // Sudah paling awal: tidak bisa naik lagi.
    expect(manager.shiftQueued(three, earlier: true), isFalse);
  });

  test('DownloadManager: ulangi semua gagal lalu bersihkan yang gagal',
      () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final history = HistoryStore(prefs);
    final manager = DownloadManager(
      history: history,
      downloader: FailingDownloader(),
      prefs: prefs,
    );

    manager.enqueue(_result('a'), bestOption(_result('a')));
    manager.enqueue(_result('b'), bestOption(_result('b')));
    for (var i = 0; i < 50 && manager.activeCount > 0; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(manager.activeCount, 0);
    expect(manager.failedCount, 2);

    manager.retryAllFailed();
    for (var i = 0; i < 50 && manager.activeCount > 0; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(manager.failedCount, 2);
    expect(manager.doneCount, 0);

    manager.clearFailed();
    expect(manager.tasks, isEmpty);
  });
}
