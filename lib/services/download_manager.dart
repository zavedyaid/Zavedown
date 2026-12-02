import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/media.dart';
import 'downloader.dart';
import 'history_store.dart';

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
}

/// A single-slot download queue. Everything (single link, quality pick, batch)
/// funnels through here, so progress, cancel and the history gallery all work
/// the same way regardless of where a download started.
class DownloadManager extends ChangeNotifier {
  DownloadManager({required this.history, FileDownloader? downloader})
      : _downloader = downloader ?? FileDownloader();

  final HistoryStore history;
  final FileDownloader _downloader;

  final List<DownloadTask> _tasks = [];
  int _seq = 0;
  bool _running = false;

  /// Progress arrives per network chunk; rebuilding every listener 100x/second
  /// is what makes the UI stutter during a download. Coalesce to ~5 fps.
  int _lastProgressNotify = 0;
  static const _progressIntervalMs = 200;

  /// Newest task first.
  List<DownloadTask> get tasks => List.unmodifiable(_tasks);

  int get activeCount => _tasks.where((t) => t.isActive).length;
  bool get isBusy => activeCount > 0;
  bool get hasFinished => _tasks.any((t) => !t.isActive);

  DownloadTask enqueue(MediaResult result, DownloadOption option) {
    final task = DownloadTask(id: 'task-${_seq++}', result: result, option: option);
    _tasks.insert(0, task);
    notifyListeners();
    _pump();
    return task;
  }

  /// Queues a download that only starts at [at]. Works while the app is open.
  DownloadTask schedule(MediaResult result, DownloadOption option, DateTime at) {
    final task = DownloadTask(id: 'task-${_seq++}', result: result, option: option)
      ..scheduledAt = at;
    _tasks.insert(0, task);
    notifyListeners();
    final ms = at.difference(DateTime.now()).inMilliseconds;
    Timer(Duration(milliseconds: ms < 0 ? 0 : ms), _pump);
    return task;
  }

  void cancel(String id) {
    final task = _byId(id);
    if (task == null) return;
    if (task.status == TaskStatus.queued) {
      task.status = TaskStatus.canceled;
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
    _pump();
  }

  void clearFinished() {
    _tasks.removeWhere((t) => !t.isActive);
    notifyListeners();
  }

  DownloadTask? _byId(String id) {
    for (final t in _tasks) {
      if (t.id == id) return t;
    }
    return null;
  }

  Future<void> _pump() async {
    if (_running) return;
    _running = true;
    try {
      while (true) {
        final task = _oldestQueued();
        if (task == null) break;
        task.status = TaskStatus.downloading;
        notifyListeners();
        await _run(task);
        notifyListeners();
      }
    } finally {
      _running = false;
      notifyListeners();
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
      ));
    } catch (e) {
      task
        ..stage = null
        ..status = TaskStatus.error
        ..error = e.toString();
      notifyListeners();
    }
  }
}
