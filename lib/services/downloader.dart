import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../models/media.dart';
import 'http_client.dart';
import 'media_mux.dart';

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
///
/// A video-only stream ([DownloadOption.needsMux]) is downloaded twice — video
/// and audio — and remuxed on-device (MediaMuxer, no re-encode), because the
/// phone has no ffmpeg and a silent MP4 is not a download.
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
    void Function(String)? onStage,
    bool Function()? shouldCancel,
  }) async {
    final dir = await _targetDir();
    final file = File('${dir.path}/${_fileName(result, option)}');
    if (option.needsMux) {
      return _downloadAndMux(
        option,
        file,
        onProgress: onProgress,
        onStage: onStage,
        shouldCancel: shouldCancel,
      );
    }
    await _fetch(
      option.url,
      file,
      headers: option.headers,
      onProgress: onProgress,
      shouldCancel: shouldCancel,
    );
    return file;
  }

  /// Fetches the video and the audio stream into temp files, then lets the
  /// Kotlin side copy both tracks into one MP4. If remuxing fails the video is
  /// still saved and the audio kept beside it, so nothing downloaded is lost.
  Future<File> _downloadAndMux(
    DownloadOption option,
    File file, {
    void Function(DownloadProgress)? onProgress,
    void Function(String)? onStage,
    bool Function()? shouldCancel,
  }) async {
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final dir = file.parent.path;
    final videoTmp = File('$dir/.zav-$stamp.video.mp4');
    final audioExt = (option.audioFormat ?? 'M4A').toLowerCase();
    final audioTmp = File('$dir/.zav-$stamp.audio.$audioExt');

    try {
      onStage?.call('Mengunduh video');
      await _fetch(
        option.url,
        videoTmp,
        headers: option.headers,
        onProgress: onProgress,
        shouldCancel: shouldCancel,
      );
      if (shouldCancel?.call() ?? false) return videoTmp;

      onStage?.call('Mengunduh audio');
      await _fetch(
        option.audioUrl!,
        audioTmp,
        onProgress: onProgress,
        shouldCancel: shouldCancel,
      );
      if (shouldCancel?.call() ?? false) return videoTmp;

      onStage?.call('Menggabung suara');
      try {
        final muxed = await MediaMux.remux(
          video: videoTmp.path,
          audio: audioTmp.path,
          output: file.path,
        );
        await _quietDelete(videoTmp);
        await _quietDelete(audioTmp);
        return File(muxed);
      } catch (e) {
        debugPrint('ZaveDown: gabung audio gagal -> $e');
        // Keep what we have: the video plus the audio track as a sidecar file.
        final base = _fileNameWithoutExt(file);
        final sidecar = File('$dir/$base-audio.$audioExt');
        try {
          await audioTmp.rename(sidecar.path);
          await videoTmp.rename(file.path);
        } catch (_) {}
        onStage?.call('Audio disimpan terpisah — gabung gagal');
        return file;
      }
    } catch (e) {
      await _quietDelete(videoTmp);
      await _quietDelete(audioTmp);
      rethrow;
    }
  }

  Future<void> _fetch(
    String url,
    File file, {
    Map<String, String>? headers,
    void Function(DownloadProgress)? onProgress,
    bool Function()? shouldCancel,
  }) async {
    final request = http.Request('GET', Uri.parse(url));
    request.headers
      ..addAll(browserHeaders(extra: {'Accept': '*/*'}))
      ..addAll(headers ?? const {});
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

    if (canceled) return;
    if (received == 0) {
      await _quietDelete(file);
      throw HttpError('File kosong — sumber menolak unduhan');
    }
  }

  Future<void> _quietDelete(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }

  String _fileNameWithoutExt(File file) {
    final name = file.uri.pathSegments.isEmpty ? file.path : file.uri.pathSegments.last;
    return name.replaceAll(RegExp(r'\.[^.]+$'), '');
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
