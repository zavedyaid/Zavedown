import 'dart:convert';
import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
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

/// Set to a non-null update the moment a newer build is known to exist. Every
/// media-download entry point listens to this and refuses to start while it is
/// set, so a pending update can never be skipped.
final ValueNotifier<UpdateInfo?> updateGate = ValueNotifier<UpdateInfo?>(null);

/// The per-ABI APK published for a release.
///
/// `versionCode` matters: `flutter build apk --split-per-abi` stamps each split
/// with `base + abiOffset` (arm64 +2000, x86_64 +4000, …), so the installed
/// versionCode is NOT the manifest's. Comparing the wrong one makes the app
/// believe it is newer than the release and silently never update.
class AbiAsset {
  const AbiAsset({required this.url, required this.sha256, this.versionCode = 0});
  final String url;
  final String sha256;
  final int versionCode;

  factory AbiAsset.fromJson(Map<String, dynamic> json) => AbiAsset(
        url: json['url']?.toString() ?? '',
        sha256: json['sha256']?.toString() ?? '',
        versionCode: (json['versionCode'] as num?)?.toInt() ?? 0,
      );
}

/// Metadata published next to every release APK as `latest.json`.
class UpdateInfo {
  const UpdateInfo({
    required this.versionCode,
    required this.versionName,
    required this.apkUrl,
    required this.sha256,
    this.abis = const {},
  });

  final int versionCode;
  final String versionName;

  /// Universal/full APK — the fallback for clients that predate `abis`.
  final String apkUrl;
  final String sha256;

  /// abi name -> asset, e.g. `{'arm64-v8a': AbiAsset(...)}`.
  final Map<String, AbiAsset> abis;

  /// The versionCode to compare against for THIS device: the split's own code
  /// when the manifest carries one, else the universal one.
  int get versionCodeForThisDevice {
    final v = forThisDevice?.versionCode ?? 0;
    return v > 0 ? v : versionCode;
  }

  factory UpdateInfo.fromJson(Map<String, dynamic> json) {
    final raw = json['abis'];
    final abis = <String, AbiAsset>{};
    if (raw is Map) {
      raw.forEach((k, v) {
        if (v is Map) abis[k.toString()] = AbiAsset.fromJson(v.cast<String, dynamic>());
      });
    }
    return UpdateInfo(
      versionCode: (json['versionCode'] as num?)?.toInt() ?? 0,
      versionName: json['versionName']?.toString() ?? '',
      apkUrl: json['apkUrl']?.toString() ?? '',
      sha256: json['sha256']?.toString() ?? '',
      abis: abis,
    );
  }

  /// The APK matching this device, or null when the manifest has no split for
  /// it (in which case the universal APK is used).
  AbiAsset? get forThisDevice => abis[Updater.deviceAbi];

  /// Bytes the user will actually download for this device.
  String get downloadUrl => forThisDevice?.url.isNotEmpty == true
      ? forThisDevice!.url
      : apkUrl;

  String get downloadSha =>
      forThisDevice?.sha256.isNotEmpty == true ? forThisDevice!.sha256 : sha256;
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

  /// Test hook: force the ABI used for manifest lookups.
  @visibleForTesting
  static String? abiOverride;

  /// Android ABI name for this build, matching the keys in `latest.json`.
  /// Releases are split per ABI, so the update download only carries the
  /// native libraries this device actually runs.
  static String get deviceAbi {
    if (abiOverride != null) return abiOverride!;
    try {
      final name = Abi.current().toString();
      debugPrint('ZaveDown: raw Abi.current() = "$name"');
      if (name.endsWith('androidArm64')) return 'arm64-v8a';
      if (name.endsWith('androidArm')) return 'armeabi-v7a';
      if (name.endsWith('androidX64')) return 'x86_64';
      if (name.endsWith('androidIA32')) return 'x86';
    } catch (e) {
      debugPrint('ZaveDown: Abi.current() threw -> $e');
    }
    return '';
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
    if (info.downloadUrl.isEmpty) throw UpdateError('Manifest tidak berisi apkUrl');

    final current = await installedVersionCode();
    return info.versionCodeForThisDevice > current ? info : null;
  }

  /// Downloads the APK for this device's ABI into the cache dir, reporting
  /// 0..1 progress, and refuses a truncated/corrupt file via SHA-256.
  static Future<File> download(
    UpdateInfo info, {
    void Function(double progress)? onProgress,
  }) async {
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/zavedown-update.apk');
    if (await file.exists()) await file.delete();

    final req = http.Request('GET', Uri.parse(info.downloadUrl));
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
    final expected = info.downloadSha;
    if (expected.isNotEmpty) {
      final digest = sha256.convert(await file.readAsBytes()).toString();
      if (digest.toLowerCase() != expected.toLowerCase()) {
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
}
