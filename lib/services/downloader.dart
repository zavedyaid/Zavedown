import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../models/media.dart';
import 'http_client.dart';

class DownloadProgress {
  const DownloadProgress(this.received, this.total);
  final int received;
  final int total;

  double? get fraction => total > 0 ? received / total : null;

  String get receivedLabel => _fmt(received);
  String get totalLabel => total > 0 ? _fmt(total) : '?';

  static String _fmt(int bytes) {
    const units = ['B', 'KB', 'MB', 'GB'];
    var value = bytes.toDouble();
    var unit = 0;
    while (value >= 1024 && unit < units.length - 1) {
      value /= 1024;
      unit++;
    }
    return '${value >= 100 || unit == 0 ? value.toStringAsFixed(0) : value.toStringAsFixed(1)} ${units[unit]}';
  }
}

/// Saves a resolved stream to disk. Files land in a public-ish folder
/// (Android/data/<pkg>/files/ZaveDown) so no storage permission is required.
class FileDownloader {
  FileDownloader();

  Future<Directory> _targetDir() async {
    Directory? dir;
    try {
      dir = await getExternalStorageDirectory();
    } catch (_) {
      dir = null;
    }
    dir ??= await getApplicationDocumentsDirectory();
    final target = Directory('${dir.path}/ZaveDown');
    if (!await target.exists()) await target.create(recursive: true);
    return target;
  }

  /// Streams [option] to disk. When [shouldCancel] returns true mid-stream the
  /// partial file is returned un-deleted so the caller can clean it up; a
  /// completed-but-canceled download is the caller's call to make.
  Future<File> download(
    DownloadOption option,
    MediaResult result, {
    void Function(DownloadProgress)? onProgress,
    bool Function()? shouldCancel,
  }) async {
    final dir = await _targetDir();
    final file = File('${dir.path}/${_fileName(result, option)}');

    final request = http.Request('GET', Uri.parse(option.url));
    request.headers
      ..addAll(browserHeaders(extra: {'Accept': '*/*'}))
      ..addAll(option.headers ?? const {});
    final response = await httpClient.send(request).timeout(const Duration(seconds: 30));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw HttpError('Server balas ${response.statusCode}', response.statusCode);
    }

    final total = response.contentLength ?? 0;
    final sink = file.openWrite();
    var received = 0;
    var canceled = false;
    try {
      await for (final chunk in response.stream) {
        if (shouldCancel?.call() ?? false) {
          canceled = true;
          break;
        }
        sink.add(chunk);
        received += chunk.length;
        onProgress?.call(DownloadProgress(received, total));
      }
      await sink.flush();
    } finally {
      await sink.close();
    }

    if (canceled) return file;
    if (received == 0) {
      try {
        await file.delete();
      } catch (_) {}
      throw HttpError('File kosong — sumber menolak unduhan');
    }
    return file;
  }

  String _fileName(MediaResult result, DownloadOption option) {
    final base = _slug(result.title);
    final tag = option.quality ?? option.ext;
    return '${base.isEmpty ? 'zavedown' : base}-$tag.${option.ext}';
  }

  String _slug(String input) {
    final cleaned = input
        .replaceAll(RegExp(r'[^\w\-. ]+'), '_')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return cleaned.length > 60 ? cleaned.substring(0, 60).trim() : cleaned;
  }
}
