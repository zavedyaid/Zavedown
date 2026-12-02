import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:zavedown/models/media.dart';
import 'package:zavedown/services/download_manager.dart';
import 'package:zavedown/services/downloader.dart';
import 'package:zavedown/services/history_store.dart';

class NoopDownloader extends FileDownloader {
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
    final file = File('${Directory.systemTemp.path}/zavedown-sched-${order.length}.bin');
    await file.writeAsBytes([1]);
    return file;
  }
}

MediaResult _r(String t) => MediaResult(
      platform: 'tiktok',
      title: t,
      downloads: [DownloadOption(label: 'HD', url: 'https://x/$t', format: 'MP4')],
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('formatCount abbreviates thousands and millions', () {
    expect(formatCount(0), '0');
    expect(formatCount(999), '999');
    expect(formatCount(108400), '108.4K');
    expect(formatCount(24400), '24.4K');
    expect(formatCount(1200000), '1.2M');
    expect(formatCount(null), '0');
  });

  test('a future-scheduled task does not run until its time', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final fake = NoopDownloader();
    final manager = DownloadManager(history: HistoryStore(prefs), downloader: fake);

    manager.schedule(_r('later'), _r('later').downloads.first,
        DateTime.now().add(const Duration(hours: 2)));
    manager.enqueue(_r('now'), _r('now').downloads.first);

    for (var i = 0; i < 50 && manager.activeCount > 1; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }

    // Only the immediate task ran; the scheduled one is still pending.
    expect(fake.order, ['https://x/now']);
    final sched = manager.tasks.firstWhere((t) => t.title == 'later');
    expect(sched.isScheduled, isTrue);
    expect(sched.status, TaskStatus.queued);
  });

  test('slideshow results expose isSlideshow', () {
    final r = MediaResult(
      platform: 'tiktok',
      title: 'x',
      downloads: const [],
      slides: const ['https://x/1.jpg', 'https://x/2.jpg'],
    );
    expect(r.isSlideshow, isTrue);
    expect(r.previewVideo, isNull);
  });
}
