#!/usr/bin/env dart
// ZaveDown "doctor" — quick health check for every moving part the app talks
// to. Run from the repo root:
//
//   dart run tool/doctor.dart
//
// Checks the mirror (healthz, latest.json, APK headers, patch headers) and the
// Pinterest search route, then prints a PASS/WARN/FAIL table. Exit code is 0
// only when nothing FAILed, so it can gate a deploy script.

import 'dart:convert';
import 'dart:io';

const mirror = String.fromEnvironment(
  'DOCTOR_MIRROR',
  defaultValue: 'https://zavedown.zavedya.id',
);

var _failures = 0;

void main(List<String> args) async {
  final base = args.isNotEmpty ? args.first.replaceAll(RegExp(r'/$'), '') : mirror;
  stdout.writeln('ZaveDown doctor · $base');
  stdout.writeln('=' * 56);

  final health = await _checkHealth('$base/healthz');
  final latest = await _checkLatest('$base/latest.json');
  if (latest != null) {
    await _checkApk('$base/apk/arm64-v8a', latest);
    await _checkPatches('$base', latest);
  }
  await _checkPinterest('$base/pinterest/search?q=cat&kind=photo');

  stdout.writeln('=' * 56);
  if (_failures == 0) {
    stdout.writeln('Semua jalur utama OK.');
  } else {
    stdout.writeln('$_failures pemeriksaan GAGAL.');
    exitCode = 1;
  }
  if (health != null) stdout.writeln('mirror version: $health');
}

class _Latest {
  _Latest(this.versionName, this.size, this.apkUrl, this.abis);
  final String versionName;
  final int size;
  final String apkUrl;
  final Map<String, dynamic> abis;
}

Future<String?> _checkHealth(String url) async {
  final res = await _get(url);
  if (res == null) {
    _failures++;
    stdout.writeln('FAIL  healthz · tidak bisa dihubungi');
    return null;
  }
  if (res.status != 200) {
    _failures++;
    stdout.writeln('FAIL  healthz · HTTP ${res.status}');
    return null;
  }
  var version = '?';
  try {
    version = (jsonDecode(res.body) as Map)['version']?.toString() ?? '?';
  } catch (_) {}
  stdout.writeln('PASS  healthz · v$version · ${res.ms} ms');
  return version;
}

Future<_Latest?> _checkLatest(String url) async {
  final res = await _get(url);
  if (res == null || res.status != 200) {
    _failures++;
    stdout.writeln('FAIL  latest.json · HTTP ${res?.status ?? 'x'}');
    return null;
  }
  try {
    final j = jsonDecode(res.body) as Map<String, dynamic>;
    final version = j['versionName']?.toString() ?? '?';
    final size = (j['size'] as num?)?.toInt() ?? 0;
    final apkUrl = j['apkUrl']?.toString() ?? '';
    final abis = (j['abis'] as Map?)?.cast<String, dynamic>() ?? const {};
    final patches = abis.values
        .whereType<Map>()
        .expand((a) => (a['patches'] as List? ?? const []))
        .length;
    stdout.writeln(
        'PASS  latest.json · v$version · $size byte · ${abis.length} ABI · $patches patch');
    return _Latest(version, size, apkUrl, abis);
  } catch (e) {
    _failures++;
    stdout.writeln('FAIL  latest.json · JSON rusak: $e');
    return null;
  }
}

Future<void> _checkApk(String url, _Latest latest) async {
  final res = await _head(url);
  if (res == null || res.status != 200) {
    _failures++;
    stdout.writeln('FAIL  APK arm64 · HTTP ${res?.status ?? 'x'}');
    return;
  }
  final length = res.contentLength;
  if (length != latest.size) {
    _failures++;
    stdout.writeln(
        'FAIL  APK arm64 · content-length $length != manifest ${latest.size}');
    return;
  }
  stdout.writeln('PASS  APK arm64 · $length byte · ${res.ms} ms');
}

Future<void> _checkPatches(String base, _Latest latest) async {
  final arm = latest.abis['arm64-v8a'];
  if (arm is! Map) {
    stdout.writeln('SKIP  patch · manifest tanpa abis arm64-v8a');
    return;
  }
  final patches = arm['patches'];
  if (patches is! List || patches.isEmpty) {
    stdout.writeln('SKIP  patch · tidak ada patch untuk arm64-v8a');
    return;
  }
  final first = patches.first as Map;
  final url = first['url']?.toString() ?? '';
  final size = (first['size'] as num?)?.toInt() ?? 0;
  if (url.isEmpty) {
    _failures++;
    stdout.writeln('FAIL  patch · entri pertama tanpa url');
    return;
  }
  final absolute = url.startsWith('http') ? url : '$base$url';
  final res = await _head(absolute);
  if (res == null || res.status != 200) {
    _failures++;
    stdout.writeln('FAIL  patch · HTTP ${res?.status ?? 'x'} · $url');
    return;
  }
  if (size > 0 && res.contentLength != size) {
    _failures++;
    stdout.writeln(
        'FAIL  patch · content-length ${res.contentLength} != manifest $size');
    return;
  }
  stdout.writeln('PASS  patch · ${res.contentLength} byte · ${res.ms} ms');
}

Future<void> _checkPinterest(String url) async {
  final res = await _get(url, timeout: const Duration(seconds: 20));
  if (res == null) {
    _failures++;
    stdout.writeln('FAIL  pinterest/search · tidak bisa dihubungi');
    return;
  }
  if (res.status != 200) {
    _failures++;
    stdout.writeln('FAIL  pinterest/search · HTTP ${res.status}');
    return;
  }
  try {
    final j = jsonDecode(res.body) as Map;
    final hits = (j['hits'] as List?)?.length ??
        (j['results'] as List?)?.length ??
        (j['pins'] as List?)?.length ??
        -1;
    if (hits == 0) {
      stdout.writeln('WARN  pinterest/search · 200 tapi 0 hasil');
    } else {
      stdout.writeln('PASS  pinterest/search · $hits hasil · ${res.ms} ms');
    }
  } catch (_) {
    stdout.writeln('WARN  pinterest/search · 200 tapi bukan JSON');
  }
}

class _Res {
  _Res(this.status, this.body, this.contentLength, this.ms);
  final int status;
  final String body;
  final int? contentLength;
  final int ms;
}

Future<_Res?> _get(String url,
    {Duration timeout = const Duration(seconds: 12)}) async {
  final watch = Stopwatch()..start();
  final client = HttpClient()..connectionTimeout = timeout;
  try {
    final req = await client.getUrl(Uri.parse(url));
    req.headers.set(HttpHeaders.userAgentHeader, 'ZaveDown-doctor/1.0');
    final res = await req.close().timeout(timeout);
    final body = await res.transform(utf8.decoder).join();
    watch.stop();
    return _Res(res.statusCode, body, res.contentLength, watch.elapsedMilliseconds);
  } catch (_) {
    watch.stop();
    return null;
  } finally {
    client.close(force: true);
  }
}

Future<_Res?> _head(String url,
    {Duration timeout = const Duration(seconds: 12)}) async {
  final watch = Stopwatch()..start();
  final client = HttpClient()..connectionTimeout = timeout;
  try {
    final req = await client.headUrl(Uri.parse(url));
    req.headers.set(HttpHeaders.userAgentHeader, 'ZaveDown-doctor/1.0');
    final res = await req.close().timeout(timeout);
    watch.stop();
    return _Res(res.statusCode, '', res.contentLength, watch.elapsedMilliseconds);
  } catch (_) {
    watch.stop();
    return null;
  } finally {
    client.close(force: true);
  }
}
