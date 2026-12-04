import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:zavedown/models/media.dart';
import 'package:zavedown/services/download_manager.dart';
import 'package:zavedown/services/history_store.dart';

MediaResult _result(String title) => MediaResult(
      platform: 'tiktok',
      title: title,
      downloads: [
        DownloadOption(label: 'HD · no watermark', url: 'https://x/$title', format: 'MP4'),
        DownloadOption(label: 'Audio', url: 'https://x/$title.mp3', format: 'MP3'),
      ],
      author: 'budi',
      sourceUrl: 'https://tiktok.com/@budi/video/$title',
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('favorit tersimpan dan tidak menghilangkan metadata lain', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = HistoryStore(prefs);
    await store.add(HistoryRecord(
      title: 'klip',
      platform: 'tiktok',
      path: '/x/klip.mp4',
      ext: 'mp4',
      bytes: 2048,
      savedAt: DateTime.now(),
      author: 'budi',
      sourceUrl: 'https://tiktok.com/@budi/video/1',
    ));

    await store.toggleFavorite('/x/klip.mp4');

    final reloaded = HistoryStore(prefs);
    expect(reloaded.records.single.favorite, isTrue);
    expect(reloaded.records.single.author, 'budi');
    expect(reloaded.records.single.bytes, 2048);

    await reloaded.toggleFavorite('/x/klip.mp4');
    expect(HistoryStore(prefs).records.single.favorite, isFalse);
  });

  test('hasSource mencocokkan URL tanpa peduli query, kapital dan slash', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = HistoryStore(prefs);
    await store.add(HistoryRecord(
      title: 'klip',
      platform: 'tiktok',
      path: '/x/klip.mp4',
      ext: 'mp4',
      bytes: 1,
      savedAt: DateTime.now(),
      sourceUrl: 'https://Example.com/Video/123?utm=1',
    ));

    expect(store.hasSource('https://example.com/video/123/'), isTrue);
    expect(store.hasSource('https://example.com/video/124'), isFalse);
    expect(store.hasSource(null), isFalse);
  });

  test('antrian terjadwal dipulihkan urut terbaru-dulu setelah restart', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final at = DateTime.now().add(const Duration(hours: 1));

    final first = DownloadManager(history: HistoryStore(prefs), prefs: prefs);
    final a = _result('a');
    final b = _result('b');
    first.schedule(a, bestOption(a), at);
    first.schedule(b, bestOption(b), at);
    // Timer jadwal tidak boleh menggantung di test.
    first.dispose();

    final restarted =
        DownloadManager(history: HistoryStore(prefs), prefs: prefs);
    await restarted.restore();
    await restarted.restore(); // aman dipanggil dua kali

    expect(restarted.tasks.map((t) => t.title).toList(), ['b', 'a']);
    expect(restarted.tasks.every((t) => t.status == TaskStatus.queued), isTrue);
    restarted.dispose();
  });

  test('task JSON bolak-balik mempertahankan mux, header dan jadwal', () {
    final option = DownloadOption(
      label: 'HD',
      url: 'https://x/v',
      quality: 'hd',
      format: 'MP4',
      size: '5 MB',
      headers: const {'Referer': 'https://x'},
      audioUrl: 'https://x/a',
      audioFormat: 'M4A',
    );
    final task = DownloadTask(id: 't1', result: _result('a'), option: option)
      ..scheduledAt = DateTime(2026, 12, 5, 10, 30);

    final back = DownloadTask.fromJson(task.toJson())!;
    expect(back.id, 't1');
    expect(back.result.title, 'a');
    expect(back.option.headers, {'Referer': 'https://x'});
    expect(back.option.audioUrl, 'https://x/a');
    expect(back.option.format, 'MP4');
    expect(back.scheduledAt, DateTime(2026, 12, 5, 10, 30));
  });
}
