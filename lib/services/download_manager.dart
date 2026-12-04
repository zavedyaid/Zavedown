import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/media.dart';
import 'downloader.dart';
import 'history_store.dart';
import 'link_tools.dart';

enum TaskStatus { queued, downloading, done, error, canceled }

/// A single download in the queue: what to fetch, and how it is going.
class DownloadTask {
  DownloadTask({required this.id, required this.result, required this.option});

  final String id;
  final MediaResult result;
  final DownloadOption option;

  TaskStatus status = TaskStatus.queued;
  DownloadProgress? progress;

  /// Human-readable phase while running ("Mengunduh audio", "Menggabung suara").
  String? stage;
  String? path;
  String? error;
  bool cancelRequested = false;

  /// When set to a future time, the task waits until then before running.
  DateTime? scheduledAt;

  bool get isActive =>
      status == TaskStatus.queued || status == TaskStatus.downloading;
  bool get isScheduled =>
      status == TaskStatus.queued &&
      scheduledAt != null &&
      scheduledAt!.isAfter(DateTime.now());
  String get title => result.title;

  /// Task yang belum mulai — satu-satunya yang perlu disimpan ke disk supaya
  /// antrian tidak hilang saat app ditutup.
  Map<String, dynamic> toJson() => {
        'id': id,
        'result': _resultJson(result),
        'option': _optionJson(option),
        if (scheduledAt != null) 'scheduledAt': scheduledAt!.toIso8601String(),
      };

  static DownloadTask? fromJson(Map<String, dynamic> j) {
    final result = _resultFromJson(j['result']);
    final option = _optionFromJson(j['option']);
    if (result == null || option == null) return null;
    final at = DateTime.tryParse(j['scheduledAt']?.toString() ?? '');
    return DownloadTask(
      id: j['id']?.toString() ?? 'task-${DateTime.now().microsecondsSinceEpoch}',
      result: result,
      option: option,
    )..scheduledAt = at;
  }

  static Map<String, dynamic> _optionJson(DownloadOption o) => {
        'label': o.label,
        'url': o.url,
        if (o.quality != null) 'quality': o.quality,
        if (o.format != null) 'format': o.format,
        'watermark': o.watermark,
        if (o.size != null) 'size': o.size,
        if (o.headers != null) 'headers': o.headers,
        if (o.audioUrl != null) 'audioUrl': o.audioUrl,
        if (o.audioFormat != null) 'audioFormat': o.audioFormat,
      };

  static DownloadOption? _optionFromJson(Object? raw) {
    if (raw is! Map) return null;
    final j = raw.cast<String, dynamic>();
    final url = j['url']?.toString() ?? '';
    if (url.isEmpty) return null;
    return DownloadOption(
      label: j['label']?.toString() ?? 'Download',
      url: url,
      quality: j['quality']?.toString(),
      format: j['format']?.toString(),
      watermark: j['watermark'] == true,
      size: j['size']?.toString(),
      headers: (j['headers'] as Map?)?.cast<String, String>(),
      audioUrl: j['audioUrl']?.toString(),
      audioFormat: j['audioFormat']?.toString(),
    );
  }

  static Map<String, dynamic> _resultJson(MediaResult r) => {
        'platform': r.platform,
        'title': r.title,
        'downloads': r.downloads.map(_optionJson).toList(),
        if (r.author != null) 'author': r.author,
        if (r.authorHandle != null) 'authorHandle': r.authorHandle,
        if (r.authorAvatar != null) 'authorAvatar': r.authorAvatar,
        if (r.thumbnail != null) 'thumbnail': r.thumbnail,
        if (r.duration != null) 'duration': r.duration,
        if (r.sourceUrl != null) 'sourceUrl': r.sourceUrl,
        if (r.provider.isNotEmpty) 'provider': r.provider,
      };

  static MediaResult? _resultFromJson(Object? raw) {
    if (raw is! Map) return null;
    final j = raw.cast<String, dynamic>();
    final downloads = (j['downloads'] as List?)
            ?.map(_optionFromJson)
            .whereType<DownloadOption>()
            .toList() ??
        const <DownloadOption>[];
    if (downloads.isEmpty) return null;
    return MediaResult(
      platform: j['platform']?.toString() ?? 'link',
      title: j['title']?.toString() ?? 'Media',
      downloads: downloads,
      author: j['author']?.toString(),
      authorHandle: j['authorHandle']?.toString(),
      authorAvatar: j['authorAvatar']?.toString(),
      thumbnail: j['thumbnail']?.toString(),
      duration: (j['duration'] as num?)?.toInt(),
      sourceUrl: j['sourceUrl']?.toString(),
      provider: j['provider']?.toString() ?? '',
    );
  }
}

/// A single-slot download queue. Everything (single link, quality pick, batch)
/// funnels through here, so progress, cancel and the history gallery all work
/// the same way regardless of where a download started.
///
/// Tasks that have not started yet are persisted to [SharedPreferences], so
/// closing the app no longer throws the queue away, and a task scheduled for
/// later gets a timer even if it was queued in a previous session.
class DownloadManager extends ChangeNotifier {
  DownloadManager({
    required this.history,
    FileDownloader? downloader,
    SharedPreferences? prefs,
  })  : _downloader = downloader ?? FileDownloader(),
        _prefs = prefs;

  final HistoryStore history;
  final FileDownloader _downloader;
  final SharedPreferences? _prefs;

  static const _queueKey = 'download_queue';

  final List<DownloadTask> _tasks = [];
  int _seq = 0;
  bool _running = false;
  bool _paused = false;
  Timer? _wake;
  bool _restored = false;

  /// Progress arrives per network chunk; rebuilding every listener 100x/second
  /// is what makes the UI stutter during a download. Coalesce to ~5 fps.
  int _lastProgressNotify = 0;
  static const _progressIntervalMs = 200;

  /// Newest task first.
  List<DownloadTask> get tasks => List.unmodifiable(_tasks);

  int get activeCount => _tasks.where((t) => t.isActive).length;
  bool get isBusy => activeCount > 0;
  bool get hasFinished => _tasks.any((t) => !t.isActive);

  int get queuedCount =>
      _tasks.where((t) => t.status == TaskStatus.queued).length;
  int get runningCount =>
      _tasks.where((t) => t.status == TaskStatus.downloading).length;
  int get doneCount => _tasks.where((t) => t.status == TaskStatus.done).length;
  int get failedCount =>
      _tasks.where((t) => t.status == TaskStatus.error).length;
  int get canceledCount =>
      _tasks.where((t) => t.status == TaskStatus.canceled).length;

  /// Total byte dari task yang ukurannya sudah diketahui resolver (banyak
  /// provider tidak mengirim size, jadi ini perkiraan, bukan janji).
  int get knownBytes => _tasks.fold<int>(
      0, (sum, t) => sum + (parseSizeLabel(t.option.size) ?? 0));

  /// Berapa worker yang dipakai `_pump` — dibaca ulang tiap putaran supaya
  /// perubahan di Pengaturan langsung berlaku tanpa restart.
  int get _maxParallel => (_prefs?.getInt('max_parallel') ?? 1).clamp(1, 3);

  String _nextId() =>
      'task-${DateTime.now().microsecondsSinceEpoch}-${_seq++}';

  DownloadTask enqueue(MediaResult result, DownloadOption option) {
    final task = DownloadTask(id: _nextId(), result: result, option: option);
    _tasks.insert(0, task);
    notifyListeners();
    _persist();
    _pump();
    return task;
  }

  /// Queues a download that only starts at [at]. Works while the app is open;
  /// the task is persisted so a restart keeps the schedule too.
  DownloadTask schedule(MediaResult result, DownloadOption option, DateTime at) {
    final task = DownloadTask(id: _nextId(), result: result, option: option)
      ..scheduledAt = at;
    _tasks.insert(0, task);
    notifyListeners();
    _persist();
    _armSchedule();
    return task;
  }

  /// Restores the not-yet-started tasks saved by a previous session. Safe to
  /// call more than once; downloads that were mid-flight stay gone (their
  /// partial file is meaningless without a resume offset).
  Future<void> restore() async {
    if (_restored) return;
    _restored = true;
    final prefs = _prefs;
    if (prefs == null) return;
    _paused = prefs.getBool('queue_paused') ?? false;
    final raw = prefs.getString(_queueKey);
    if (raw == null || raw.isEmpty) return;
    try {
      final list = jsonDecode(raw) as List;
      final restored = list
          .whereType<Map>()
          .map((e) => DownloadTask.fromJson(e.cast<String, dynamic>()))
          .whereType<DownloadTask>()
          .toList();
      if (restored.isEmpty) return;
      // `restored` sudah urut terbaru-dulu (sama seperti `_tasks`); jangan
      // dibalik, itu membuat antrian lama tereksekusi terbalik.
      _tasks.addAll(restored);
      notifyListeners();
      _armSchedule();
      _pump();
    } catch (_) {
      // Corrupt queue: just start clean.
      await prefs.remove(_queueKey);
    }
  }

  void cancel(String id) {
    final task = _byId(id);
    if (task == null) return;
    if (task.status == TaskStatus.queued) {
      task.status = TaskStatus.canceled;
      _persist();
      notifyListeners();
    } else if (task.status == TaskStatus.downloading) {
      task.cancelRequested = true;
      notifyListeners();
    }
  }

  void retry(String id) {
    final task = _byId(id);
    if (task == null || task.status != TaskStatus.error) return;
    task
      ..status = TaskStatus.queued
      ..error = null
      ..progress = null
      ..cancelRequested = false;
    notifyListeners();
    _persist();
    _pump();
  }

  void clearFinished() {
    _tasks.removeWhere((t) => !t.isActive);
    _persist();
    notifyListeners();
  }

  /// Batalkan semua task yang belum mulai (yang sedang jalan tidak disentuh).
  void cancelQueued() {
    var changed = false;
    for (final t in _tasks) {
      if (t.status != TaskStatus.queued) continue;
      t.status = TaskStatus.canceled;
      changed = true;
    }
    if (!changed) return;
    _persist();
    notifyListeners();
  }

  /// Buang hanya task yang gagal/dibatalkan; yang selesai tetap di daftar.
  void clearFailed() {
    _tasks.removeWhere(
        (t) => t.status == TaskStatus.error || t.status == TaskStatus.canceled);
    _persist();
    notifyListeners();
  }

  /// Ulangi semua task yang gagal sekaligus (mis. setelah mirror pulih).
  void retryAllFailed() {
    var changed = false;
    for (final t in _tasks) {
      if (t.status != TaskStatus.error) continue;
      t
        ..status = TaskStatus.queued
        ..error = null
        ..progress = null
        ..cancelRequested = false;
      changed = true;
    }
    if (!changed) return;
    notifyListeners();
    _persist();
    _pump();
  }

  /// Geser task yang belum mulai satu langkah lebih awal/akhir dalam antrian.
  /// Hanya sesama task `queued` yang ditukar; yang sedang jalan tidak
  /// dipindahkan supaya progresnya tidak kacau.
  bool shiftQueued(String id, {required bool earlier}) {
    final queued = _tasks.reversed
        .where((t) => t.status == TaskStatus.queued)
        .toList();
    final i = queued.indexWhere((t) => t.id == id);
    if (i < 0) return false;
    final j = earlier ? i - 1 : i + 1;
    if (j < 0 || j >= queued.length) return false;
    final task = queued.removeAt(i);
    queued.insert(j, task);
    // Isi ulang slot queued dari belakang (paling tua = dieksekusi dulu).
    final iter = queued.iterator;
    for (var k = _tasks.length - 1; k >= 0; k--) {
      if (_tasks[k].status != TaskStatus.queued) continue;
      iter.moveNext();
      _tasks[k] = iter.current;
    }
    notifyListeners();
    _persist();
    return true;
  }

  /// Jeda antrian: tugas yang sedang jalan diselesaikan, yang berikutnya tidak
  /// dimulai sampai [resumeAll].
  bool get isPaused => _paused;

  void pauseAll() {
    if (_paused) return;
    _paused = true;
    _prefs?.setBool('queue_paused', true);
    notifyListeners();
  }

  void resumeAll() {
    if (!_paused) return;
    _paused = false;
    _prefs?.setBool('queue_paused', false);
    notifyListeners();
    _pump();
  }

  DownloadTask? _byId(String id) {
    for (final t in _tasks) {
      if (t.id == id) return t;
    }
    return null;
  }

  /// Jadwalkan timer untuk task terjadwal paling awal. Tanpa ini, task yang
  /// dijadwalkan ke depan tidak pernah dibangunkan karena `_pump` berhenti
  /// begitu tidak ada task yang siap.
  void _armSchedule() {
    _wake?.cancel();
    _wake = null;
    DateTime? earliest;
    for (final t in _tasks) {
      if (t.status != TaskStatus.queued) continue;
      final at = t.scheduledAt;
      if (at == null) continue;
      if (at.isBefore(DateTime.now())) continue;
      if (earliest == null || at.isBefore(earliest)) earliest = at;
    }
    if (earliest == null) return;
    var ms = earliest.difference(DateTime.now()).inMilliseconds;
    if (ms < 0) ms = 0;
    _wake = Timer(Duration(milliseconds: ms), () {
      _wake = null;
      _pump();
    });
  }

  Future<void> _pump() async {
    if (_running) return;
    _running = true;
    try {
      while (true) {
        if (_paused) break;
        // Ambil satu batch sesuai batas paralel. Dengan setelan 1 (default)
        // perilakunya sama seperti antrian satu-slot sebelumnya.
        final batch = <DownloadTask>[];
        final limit = _maxParallel;
        while (batch.length < limit) {
          final task = _oldestQueued();
          if (task == null) break;
          task.status = TaskStatus.downloading;
          batch.add(task);
        }
        if (batch.isEmpty) break;
        notifyListeners();
        if (batch.length == 1) {
          await _run(batch.single);
        } else {
          await Future.wait(batch.map(_run));
        }
        notifyListeners();
      }
    } finally {
      _running = false;
      notifyListeners();
      _armSchedule();
    }
  }

  /// Tasks are stored newest-first, so the oldest queued sits at the end — the
  /// batch order the user pasted is preserved. A task scheduled for later is
  /// skipped until its time comes.
  DownloadTask? _oldestQueued() {
    final now = DateTime.now();
    for (final t in _tasks.reversed) {
      if (t.status != TaskStatus.queued) continue;
      if (t.scheduledAt != null && t.scheduledAt!.isAfter(now)) continue;
      return t;
    }
    return null;
  }

  Future<void> _run(DownloadTask task) async {
    try {
      final file = await _downloader.download(
        task.option,
        task.result,
        onProgress: (p) {
          task.progress = p;
          final now = DateTime.now().millisecondsSinceEpoch;
          if (now - _lastProgressNotify < _progressIntervalMs) return;
          _lastProgressNotify = now;
          notifyListeners();
        },
        onStage: (stage) {
          task.stage = stage;
          notifyListeners();
        },
        shouldCancel: () => task.cancelRequested,
      );
      if (task.cancelRequested) {
        task.status = TaskStatus.canceled;
        try {
          await file.delete();
        } catch (_) {}
        _persist();
        return;
      }
      task
        ..path = file.path
        ..stage = null
        ..status = TaskStatus.done;
      await history.add(HistoryRecord(
        title: task.result.title,
        platform: task.result.platform,
        path: file.path,
        ext: task.option.ext,
        bytes: await file.length(),
        savedAt: DateTime.now(),
        thumbnail: task.result.thumbnail,
        sourceUrl: task.result.sourceUrl,
        quality: task.option.quality,
        author: task.result.author,
      ));
      _persist();
    } catch (e) {
      task
        ..stage = null
        ..status = TaskStatus.error
        ..error = e.toString();
      _persist();
      notifyListeners();
    }
  }

  /// Simpan task yang belum mulai (queued) ke disk. Yang sedang jalan tidak
  /// disimpan: tanpa resume offset, file setengah jadi tidak bisa dilanjutkan.
  void _persist() {
    final prefs = _prefs;
    if (prefs == null) return;
    final queued = _tasks
        .where((t) => t.status == TaskStatus.queued)
        .map((t) => t.toJson())
        .toList();
    if (queued.isEmpty) {
      prefs.remove(_queueKey);
    } else {
      prefs.setString(_queueKey, jsonEncode(queued));
    }
  }

  @override
  void dispose() {
    _wake?.cancel();
    _wake = null;
    super.dispose();
  }
}
