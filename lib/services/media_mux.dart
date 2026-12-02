import 'dart:io';

import 'package:flutter/services.dart';

/// Remuxes a video-only stream and its audio track into one MP4 on the device.
///
/// YouTube serves 720p and above as separate video/audio streams, and a Flutter
/// app has no ffmpeg. Android's MediaMuxer can copy both tracks into one MP4
/// without re-encoding, which is cheap and keeps the quality — the Kotlin side
/// lives in `MediaMux.kt`, exposed through this channel.
class MediaMux {
  static const _channel = MethodChannel('id.zavedya.zavedown/mux');

  /// Copies [video] + [audio] into [output] and returns the written path.
  /// Throws [MuxError] when the platform cannot do it or the result is empty.
  static Future<String> remux({
    required String video,
    required String audio,
    required String output,
  }) async {
    try {
      final path = await _channel.invokeMethod<String>('remux', {
        'video': video,
        'audio': audio,
        'output': output,
      });
      if (path == null || path.isEmpty) {
        throw const MuxError('hasil gabung kosong');
      }
      final file = File(path);
      if (!await file.exists() || await file.length() < 1024) {
        throw const MuxError('hasil gabung kosong');
      }
      return path;
    } on MissingPluginException {
      throw const MuxError('gabung audio tidak tersedia di platform ini');
    } on PlatformException catch (e) {
      throw MuxError(e.message ?? 'gabung audio gagal');
    }
  }
}

class MuxError implements Exception {
  const MuxError(this.message);
  final String message;

  @override
  String toString() => 'Gagal menggabung audio: $message';
}
