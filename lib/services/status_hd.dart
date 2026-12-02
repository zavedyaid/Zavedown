import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'http_client.dart';

/// Client for the Status HD render service (am panel).
///
/// The flow is: upload the picked video once → get a short code → ask the
/// service to render 1080p60/720p60 → poll until it is done → send the code to
/// the WhatsApp bot, which replies with the finished file.
class StatusHd {
  const StatusHd({this.base = kStatusHdApi, this.bot = kStatusHdBot});

  final String base;
  final String bot;

  String get pageUrl => base;

  Future<StatusHdSession> upload(
    File file, {
    void Function(double progress)? onProgress,
  }) async {
    final name = file.uri.pathSegments.isEmpty ? 'video.mp4' : file.uri.pathSegments.last;
    final uri = Uri.parse('$base/api/upload?title=${Uri.encodeQueryComponent(name)}');
    final total = await file.length();
    if (total <= 0) throw HttpError('File kosong');

    final req = http.StreamedRequest('POST', uri);
    req.contentLength = total;
    req.headers['Content-Type'] = 'video/mp4';

    var sent = 0;
    final reader = file.openRead().listen(
      (chunk) {
        req.sink.add(chunk);
        sent += chunk.length;
        onProgress?.call(total == 0 ? 0 : sent / total);
      },
      onError: (Object e) => req.sink.addError(e),
      onDone: () => req.sink.close(),
      cancelOnError: true,
    );

    try {
      final res = await httpClient.send(req);
      final body = await res.stream.bytesToString();
      if (res.statusCode != 200) {
        throw HttpError(_errorOf(body) ?? 'Upload gagal (${res.statusCode})', res.statusCode);
      }
      return StatusHdSession.fromJson(jsonDecode(body) as Map<String, dynamic>);
    } finally {
      await reader.cancel();
    }
  }

  Future<StatusHdJob> render(String code, String quality) async {
    final json = await _json(
      '$base/api/render',
      method: 'POST',
      body: jsonEncode({'code': code, 'quality': quality}),
    );
    return StatusHdJob.fromJson(json?['job'] as Map<String, dynamic>? ?? const {});
  }

  Future<StatusHdJob> status(String code) async {
    final json = await _json('$base/api/status?code=${Uri.encodeQueryComponent(code)}');
    return StatusHdJob.fromJson(json ?? const {});
  }

  String resultUrl(String code, {String? quality, bool download = false}) {
    final q = quality == null ? '' : '&quality=$quality';
    return '$base/api/result?code=${Uri.encodeQueryComponent(code)}$q'
        '${download ? '&download=1' : ''}';
  }

  /// wa.me link with the command prefilled; the user just presses send.
  String whatsappLink(String code) =>
      'https://wa.me/$bot?text=${Uri.encodeComponent('.statushd $code')}';

  Future<Map<String, dynamic>?> _json(
    String url, {
    String method = 'GET',
    String? body,
  }) async {
    final uri = Uri.parse(url);
    final res = await (method == 'POST'
            ? httpClient.post(uri,
                headers: {'Content-Type': 'application/json'}, body: body)
            : httpClient.get(uri))
        .timeout(const Duration(seconds: 45));
    final text = utf8.decode(res.bodyBytes);
    if (res.statusCode != 200) {
      throw HttpError(_errorOf(text) ?? 'Server balas ${res.statusCode}', res.statusCode);
    }
    final decoded = jsonDecode(text);
    return decoded is Map<String, dynamic> ? decoded : null;
  }

  static String? _errorOf(String body) {
    try {
      final json = jsonDecode(body);
      if (json is Map && json['error'] != null) return json['error'].toString();
    } catch (_) {}
    return null;
  }
}

class StatusHdSession {
  const StatusHdSession({
    required this.code,
    required this.title,
    required this.width,
    required this.height,
    required this.duration,
    required this.size,
    this.audio = true,
  });

  final String code;
  final String title;
  final int width;
  final int height;
  final int duration;
  final int size;
  final bool audio;

  factory StatusHdSession.fromJson(Map<String, dynamic> j) => StatusHdSession(
        code: (j['code'] ?? '').toString(),
        title: (j['title'] ?? 'Video').toString(),
        width: (j['width'] as num?)?.toInt() ?? 0,
        height: (j['height'] as num?)?.toInt() ?? 0,
        duration: ((j['duration'] as num?)?.toDouble() ?? 0).round(),
        size: (j['size'] as num?)?.toInt() ?? 0,
        audio: j['audio'] != false,
      );
}

class StatusHdJob {
  const StatusHdJob({
    required this.state,
    required this.percent,
    this.quality,
    this.error,
    this.result,
    this.size = 0,
  });

  final String state; // idle | queued | rendering | done | error
  final int percent;
  final String? quality;
  final String? error;
  final String? result;
  final int size;

  bool get isDone => state == 'done';
  bool get isRunning => state == 'queued' || state == 'rendering';
  bool get isError => state == 'error';

  factory StatusHdJob.fromJson(Map<String, dynamic> j) => StatusHdJob(
        state: (j['state'] ?? 'idle').toString(),
        percent: (j['percent'] as num?)?.toInt() ?? 0,
        quality: j['quality']?.toString(),
        error: j['error']?.toString(),
        result: j['result']?.toString(),
        size: (j['size'] as num?)?.toInt() ?? 0,
      );
}
