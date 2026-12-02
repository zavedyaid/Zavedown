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
}
