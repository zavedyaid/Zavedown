import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

import 'http_client.dart';

/// GitHub repo that publishes ZaveDown releases. Overridable at build time:
///   flutter build apk --dart-define=UPDATE_REPO=owner/repo
///   flutter build apk --dart-define=UPDATE_URL=https://host/path   (full base)
const String _kRepo = String.fromEnvironment(
  'UPDATE_REPO',
  defaultValue: 'zavedyaid/zavedown',
);
const String _kBaseOverride = String.fromEnvironment('UPDATE_URL', defaultValue: '');

/// Metadata published next to every release APK as `latest.json`.
class UpdateInfo {
  const UpdateInfo({
    required this.versionCode,
    required this.versionName,
    required this.apkUrl,
    required this.sha256,
  });

  final int versionCode;
  final String versionName;
  final String apkUrl;
  final String sha256;

  factory UpdateInfo.fromJson(Map<String, dynamic> json) => UpdateInfo(
        versionCode: (json['versionCode'] as num?)?.toInt() ?? 0,
        versionName: json['versionName']?.toString() ?? '',
        apkUrl: json['apkUrl']?.toString() ?? '',
        sha256: json['sha256']?.toString() ?? '',
      );
}

class UpdateError implements Exception {
  UpdateError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Self-update: reads `latest.json` from the repo's latest release, compares the
/// published versionCode with the installed one, downloads the APK and hands it
/// to Android's installer. The install itself is never silent — Android always
/// shows its own confirmation.
class Updater {
  static String get base {
    if (_kBaseOverride.isNotEmpty) {
      return _kBaseOverride.replaceAll(RegExp(r'/+$'), '');
    }
    return 'https://github.com/$_kRepo/releases/latest/download';
  }

  static Map<String, String> get _headers => {
        'User-Agent': kAppUA,
        'Cache-Control': 'no-cache',
        'Accept': 'application/json',
      };

  /// Current installed versionCode (Android build number).
  static Future<int> installedVersionCode() async {
    final pkg = await PackageInfo.fromPlatform();
    return int.tryParse(pkg.buildNumber) ?? 0;
  }

  static Future<String> installedVersionName() async {
    final pkg = await PackageInfo.fromPlatform();
    return pkg.version;
  }

  /// Fetches the manifest and returns non-null only when a NEWER build exists.
  static Future<UpdateInfo?> check() async {
    http.Response res;
    try {
      res = await http
          .get(Uri.parse('$base/latest.json'), headers: _headers)
          .timeout(const Duration(seconds: 20));
    } on Exception catch (e) {
      throw UpdateError('Gagal cek update: ${e.toString().split(':').last.trim()}');
    }
    if (res.statusCode != 200) {
      throw UpdateError('Manifest balas ${res.statusCode}');
    }
    Map<String, dynamic> json;
    try {
      json = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    } catch (_) {
      throw UpdateError('Manifest bukan JSON yang valid');
    }
    final info = UpdateInfo.fromJson(json);
    if (info.apkUrl.isEmpty) throw UpdateError('Manifest tidak berisi apkUrl');

    final current = await installedVersionCode();
    return info.versionCode > current ? info : null;
  }

  /// Downloads the APK into the cache dir, reporting 0..1 progress, and refuses
  /// a truncated/corrupt file by checking its SHA-256.
  static Future<File> download(
    UpdateInfo info, {
    void Function(double progress)? onProgress,
  }) async {
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/zavedown-update.apk');
    if (await file.exists()) await file.delete();

    final req = http.Request('GET', Uri.parse(info.apkUrl));
    req.headers['User-Agent'] = kAppUA;

    http.StreamedResponse res;
    try {
      res = await httpClient.send(req).timeout(const Duration(seconds: 60));
    } on Exception catch (e) {
      throw UpdateError('Gagal unduh: ${e.toString().split(':').last.trim()}');
    }
    if (res.statusCode != 200) {
      throw UpdateError('Unduhan balas ${res.statusCode}');
    }

    final total = res.contentLength ?? 0;
    final sink = file.openWrite();
    var received = 0;
    await for (final chunk in res.stream) {
      sink.add(chunk);
      received += chunk.length;
      if (total > 0 && onProgress != null) onProgress(received / total);
    }
    await sink.flush();
    await sink.close();

    if (received == 0) {
      await file.delete();
      throw UpdateError('Unduhan kosong');
    }
    if (info.sha256.isNotEmpty) {
      final digest = sha256.convert(await file.readAsBytes()).toString();
      if (digest.toLowerCase() != info.sha256.toLowerCase()) {
        await file.delete();
        throw UpdateError('File rusak (SHA-256 tidak cocok)');
      }
    }
    return file;
  }

  /// Raises Android's package installer for the downloaded APK.
  static Future<void> install(File apk) async {
    final result = await OpenFilex.open(
      apk.path,
      type: 'application/vnd.android.package-archive',
    );
    if (result.type != ResultType.done) {
      throw UpdateError('Installer tidak bisa dibuka: ${result.message}');
    }
  }

  /// True when enough time has passed since the last automatic check.
  static bool dueForAutoCheck(
    int lastCheckMillis, {
    Duration every = const Duration(hours: 6),
  }) {
    if (lastCheckMillis == 0) return true;
    return DateTime.now().millisecondsSinceEpoch - lastCheckMillis >
        every.inMilliseconds;
  }
}
