import 'dart:io';

import '../models/media.dart';
import 'history_store.dart';

/// Pure helpers behind "Pembersih Galeri" and "Ganti Nama Massal". Kept free
/// of Flutter so the grouping/preview rules can be unit-tested.
class GalleryScan {
  const GalleryScan({
    required this.duplicates,
    required this.missing,
    required this.large,
  });

  /// Groups of records that look like copies (same size + same base name).
  final List<List<HistoryRecord>> duplicates;
  final List<HistoryRecord> missing;
  final List<HistoryRecord> large;

  /// Byte yang bisa dibebaskan: file hilang (record saja) + salinan duplikat.
  int get reclaimableBytes {
    var bytes = 0;
    for (final group in duplicates) {
      for (final r in group.skip(1)) {
        bytes += r.bytes;
      }
    }
    for (final r in missing) {
      bytes += r.bytes;
    }
    return bytes;
  }

  int get issueCount =>
      missing.length + duplicates.fold<int>(0, (n, g) => n + g.length - 1);
}

/// `true` when [path] still exists on disk.
bool fileExists(String path) {
  try {
    return File(path).existsSync();
  } catch (_) {
    return false;
  }
}

GalleryScan scanGallery(
  List<HistoryRecord> records, {
  int largeBytes = 50 * 1024 * 1024,
}) {
  final missing = <HistoryRecord>[
    for (final r in records)
      if (!fileExists(r.path)) r,
  ];

  // Duplikat: ukuran sama DAN nama dasar sama (setelah akhiran -2, -3 dibuang).
  final groups = <String, List<HistoryRecord>>{};
  for (final r in records) {
    if (!fileExists(r.path)) continue;
    final key = '${r.bytes}|${baseNameKey(r.fileName)}';
    groups.putIfAbsent(key, () => []).add(r);
  }
  final duplicates = <List<HistoryRecord>>[
    for (final g in groups.values)
      if (g.length > 1) (g..sort((a, b) => b.savedAt.compareTo(a.savedAt))),
  ]..sort((a, b) => b.length.compareTo(a.length));

  final large = records.where((r) => r.bytes >= largeBytes).toList()
    ..sort((a, b) => b.bytes.compareTo(a.bytes));

  return GalleryScan(duplicates: duplicates, missing: missing, large: large);
}

/// `video-2.mp4` -> `video.mp4` so copies with a numeric suffix group together.
String baseNameKey(String fileName) {
  final dot = fileName.lastIndexOf('.');
  final stem = dot > 0 ? fileName.substring(0, dot) : fileName;
  final ext = dot > 0 ? fileName.substring(dot) : '';
  return '${stem.replaceFirst(RegExp(r'-[0-9]+$'), '')}$ext'.toLowerCase();
}

/// Replace tokens in a rename pattern:
///   `{n}`     nomor urut (1, 2, …)
///   `{n:3}`   nomor urut dengan nol di depan (001)
///   `{name}`  nama asli tanpa ekstensi
///   `{date}`  tanggal file (yyyyMMdd)
///   `{ext}`   ekstensi asli
String renamePreview(
  String pattern,
  HistoryRecord record,
  int index,
) {
  final dot = record.fileName.lastIndexOf('.');
  final base = dot > 0 ? record.fileName.substring(0, dot) : record.fileName;
  final ext = dot > 0 ? record.fileName.substring(dot + 1) : record.ext;
  final stamp = '${record.savedAt.year}'
      '${record.savedAt.month.toString().padLeft(2, '0')}'
      '${record.savedAt.day.toString().padLeft(2, '0')}';
  var out = pattern
      .replaceAll('{name}', base)
      .replaceAll('{date}', stamp)
      .replaceAll('{ext}', ext);
  out = out.replaceAllMapped(RegExp(r'\{n(?::(\d+))?\}'), (m) {
    final width = int.tryParse(m.group(1) ?? '') ?? 0;
    return index.toString().padLeft(width, '0');
  });
  // Pastikan ekstensi tetap ada walau pattern tidak menyertakannya.
  if (!out.toLowerCase().endsWith('.$ext'.toLowerCase())) out = '$out.$ext';
  return out;
}

/// Text export for "Bagikan daftar galeri": one line per file.
String exportGallery(List<HistoryRecord> records) {
  if (records.isEmpty) return 'Galeri ZaveDown kosong.';
  final b = StringBuffer()
    ..writeln('Galeri ZaveDown · ${records.length} file')
    ..writeln('${'-' * 32}');
  for (final r in records) {
    b.writeln(formatBytes(r.bytes));
    b.writeln(r.title);
    b.writeln('${r.platform} · ${r.savedAt.toIso8601String()}');
    b.writeln(r.path);
    if (r.sourceUrl != null) b.writeln(r.sourceUrl);
    b.writeln();
  }
  return b.toString();
}
