import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// One completed download, persisted so the gallery survives restarts.
class HistoryRecord {
  HistoryRecord({
    required this.title,
    required this.platform,
    required this.path,
    required this.ext,
    required this.bytes,
    required this.savedAt,
    this.thumbnail,
    this.sourceUrl,
    this.quality,
  });

  final String title;
  final String platform;
  final String path;
  final String ext;
  final int bytes;
  final DateTime savedAt;
  final String? thumbnail;
  final String? sourceUrl;
  final String? quality;

  String get fileName => path.split('/').last;
  bool get isAudio => ext == 'mp3' || ext == 'm4a';
  bool get isImage => const ['jpg', 'jpeg', 'png', 'webp'].contains(ext);

  String get sizeLabel => formatBytes(bytes);

  Map<String, dynamic> toJson() => {
        'title': title,
        'platform': platform,
        'path': path,
        'ext': ext,
        'bytes': bytes,
        'savedAt': savedAt.toIso8601String(),
        if (thumbnail != null) 'thumbnail': thumbnail,
        if (sourceUrl != null) 'sourceUrl': sourceUrl,
        if (quality != null) 'quality': quality,
      };

  factory HistoryRecord.fromJson(Map<String, dynamic> j) => HistoryRecord(
        title: j['title']?.toString() ?? 'Media',
        platform: j['platform']?.toString() ?? 'link',
        path: j['path']?.toString() ?? '',
        ext: j['ext']?.toString() ?? 'mp4',
        bytes: (j['bytes'] as num?)?.toInt() ?? 0,
        savedAt: DateTime.tryParse(j['savedAt']?.toString() ?? '') ?? DateTime.now(),
        thumbnail: j['thumbnail']?.toString(),
        sourceUrl: j['sourceUrl']?.toString(),
        quality: j['quality']?.toString(),
      );
}

String formatBytes(int bytes) {
  if (bytes <= 0) return '?';
  const units = ['B', 'KB', 'MB', 'GB'];
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  return '${value >= 100 || unit == 0 ? value.toStringAsFixed(0) : value.toStringAsFixed(1)} ${units[unit]}';
}

/// Persists the download gallery in SharedPreferences and notifies listeners
/// so the gallery screen updates the moment a download finishes.
class HistoryStore extends ChangeNotifier {
  HistoryStore(this._prefs);

  final SharedPreferences _prefs;
  static const _key = 'download_history';
  static const _cap = 200;

  List<HistoryRecord> _records = [];
  bool _loaded = false;

  List<HistoryRecord> get records {
    _load();
    return List.unmodifiable(_records);
  }

  bool get isEmpty => records.isEmpty;

  void _load() {
    if (_loaded) return;
    _loaded = true;
    final raw = _prefs.getString(_key);
    if (raw == null) return;
    try {
      final list = jsonDecode(raw) as List;
      _records = list
          .whereType<Map>()
          .map((e) => HistoryRecord.fromJson(e.cast<String, dynamic>()))
          .toList();
    } catch (_) {
      _records = [];
    }
  }

  Future<void> add(HistoryRecord record) async {
    _load();
    _records.removeWhere((e) => e.path == record.path);
    _records.insert(0, record);
    if (_records.length > _cap) _records = _records.sublist(0, _cap);
    await _save();
    notifyListeners();
  }

  Future<void> remove(String path) async {
    _load();
    _records.removeWhere((e) => e.path == path);
    await _save();
    notifyListeners();
  }

  Future<void> clear() async {
    _load();
    _records = [];
    await _save();
    notifyListeners();
  }

  Future<void> _save() =>
      _prefs.setString(_key, jsonEncode(_records.map((e) => e.toJson()).toList()));
}
