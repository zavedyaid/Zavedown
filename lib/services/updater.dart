import 'dart:convert';
import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

import 'apk_patch.dart';
import 'http_client.dart';

/// GitHub repo that publishes ZaveDown releases. Overridable at build time:
///   flutter build apk --dart-define=UPDATE_REPO=owner/repo
///   flutter build apk --dart-define=UPDATE_URL=https://host/path   (full base)
const String _kRepo = String.fromEnvironment(
  'UPDATE_REPO',
  defaultValue: 'zavedyaid/zavedown',
);
const String _kBaseOverride = String.fromEnvironment('UPDATE_URL', defaultValue: '');

/// Our own mirror (server/index.js): the same `latest.json`, with the APK and
/// the bsdiff deltas streamed from a box in the region instead of GitHub's CDN,
/// which is slow from Indonesia. The release on GitHub stays public and is the
/// source of truth — it is also the fallback below, so a down mirror never
/// blocks an update.
const String _kServerBase = String.fromEnvironment(
  'UPDATE_SERVER',
  defaultValue: 'https://zavedown.zavedya.id',
);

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
  const AbiAsset({
    required this.url,
    required this.sha256,
    this.versionCode = 0,
    this.bytes = 0,
    this.patches = const [],
  });
  final String url;
  final String sha256;
  final int versionCode;

  /// Size of the APK on the server, when the manifest knows it. Only used to
  /// show the user how big the update really is ("±1,2 MB").
  final int bytes;

  /// Deltas published for this ABI — one per previous build. Releases up to
  /// 1.8.5 only shipped the immediately previous one, so a user who skipped a
  /// version paid the full ~20 MB; CI now publishes the last few bases and the
  /// app uses whichever one matches what is installed.
  final List<AbiPatch> patches;

  /// The delta that rebuilds this APK from [installedCode], or null when none
  /// was built from that exact build.
  AbiPatch? patchFrom(int installedCode) {
    AbiPatch? best;
    for (final p in patches) {
      if (!p.appliesTo(installedCode)) continue;
      if (best == null || (p.bytes > 0 && (best.bytes == 0 || p.bytes < best.bytes))) {
        best = p;
      }
    }
    return best;
  }

  /// Newest delta regardless of the installed build (inspection only).
  AbiPatch? get patch => patches.isEmpty ? null : patches.first;

  factory AbiAsset.fromJson(Map<String, dynamic> json) {
    final patches = <AbiPatch>[];
    final rawPatches = json['patches'];
    if (rawPatches is List) {
      for (final p in rawPatches) {
        if (p is Map) {
          final patch = AbiPatch.fromJson(p.cast<String, dynamic>());
          if (patch.url.isNotEmpty) patches.add(patch);
        }
      }
    }
    // Manifests up to 1.8.5 carried a single `patch` object.
    final rawPatch = json['patch'];
    if (rawPatch is Map) {
      final legacy = AbiPatch.fromJson(rawPatch.cast<String, dynamic>());
      if (!patches.any((p) => p.fromVersionCode == legacy.fromVersionCode)) {
        patches.add(legacy);
      }
    }
    return AbiAsset(
      url: json['url']?.toString() ?? '',
      sha256: json['sha256']?.toString() ?? '',
      versionCode: (json['versionCode'] as num?)?.toInt() ?? 0,
      bytes: _bytesOf(json),
      patches: patches,
    );
  }
}

/// A bsdiff delta that rebuilds this release's APK from the installed one.
///
/// Published per ABI next to the full APK: a Flutter rebuild only changes a few
/// MB, so the update the user downloads is ~2 MB instead of ~20 MB. The delta
/// is only valid from an exact `fromVersionCode`, hence that field.
class AbiPatch {
  const AbiPatch({
    required this.url,
    required this.sha256,
    this.bytes = 0,
    this.fromVersionCode = 0,
  });
  final String url;
  final String sha256;
  final int bytes;
  final int fromVersionCode;

  /// A delta can only be applied to the build it was generated from.
  bool appliesTo(int installedCode) =>
      url.isNotEmpty && fromVersionCode > 0 && fromVersionCode == installedCode;

  factory AbiPatch.fromJson(Map<String, dynamic> json) => AbiPatch(
        url: json['url']?.toString() ?? '',
        sha256: json['sha256']?.toString() ?? '',
        bytes: _bytesOf(json),
        fromVersionCode: (json['fromVersionCode'] as num?)?.toInt() ?? 0,
      );
}

int _bytesOf(Map json) {
  final raw = json['size'] ?? json['bytes'] ?? json['fileSize'];
  if (raw is num) return raw.toInt();
  return int.tryParse(raw?.toString() ?? '') ?? 0;
}

/// What kind of change a release note describes, so the popup can put a label
/// (TAMPILAN / API / …) in front of the line instead of showing raw commit
/// titles. The release workflow classifies the commits; [infer] is the app-side
/// copy of the same rules, used only for manifests published before `changes`
/// existed.
enum UpdateKind {
  tampilan('TAMPILAN'),
  api('API'),
  fitur('FITUR'),
  fix('FIX'),
  internal('INTERNAL');

  const UpdateKind(this.label);
  final String label;

  static UpdateKind parse(String? raw) {
    final s = (raw ?? '').trim().toLowerCase();
    for (final k in UpdateKind.values) {
      if (k.name == s) return k;
    }
    return UpdateKind.infer(s);
  }

  /// Best-effort label for a bare commit subject (`notes` only, no `changes`).
  static UpdateKind infer(String text) {
    final t = text.toLowerCase();
    final head = RegExp(r'^([a-z]+)(?:\(([^)]*)\))?!?:').firstMatch(t);
    final type = head?.group(1) ?? '';
    final scope = head?.group(2) ?? '';
    const housekeeping = {
      'ci', 'docs', 'chore', 'test', 'build', 'refactor', 'release', 'revert',
    };
    if (housekeeping.contains(type) || housekeeping.contains(scope)) {
      return UpdateKind.internal;
    }
    if (t.startsWith('zavedown')) return UpdateKind.fitur;
    if (_tampilan.hasMatch(t)) return UpdateKind.tampilan;
    // A note that mentions both the API side and a feature is a feature release.
    final areas = (_api.hasMatch(t) ? 1 : 0) + (_fitur.hasMatch(t) ? 1 : 0);
    if (areas >= 2) return UpdateKind.fitur;
    if (_api.hasMatch(t)) return UpdateKind.api;
    if (_fitur.hasMatch(t)) return UpdateKind.fitur;
    if (type == 'fix' || t.contains('perbaiki') || t.contains('benerin')) {
      return UpdateKind.fix;
    }
    return UpdateKind.internal;
  }

  static final _tampilan = RegExp(
    r'\b(ui|ux|tampilan|desain|design|theme|tema|warna|font|animasi|logo|ikon|'
    r'icon|popup|layar|screen|widget|navbar|card|header|layout|style)\b',
  );
  static final _api = RegExp(
    r'\b(api|endpoint|provider|scrape|scraper|parser|resolver|network|jaringan|'
    r'http|host|domain|headers|tiktok|youtube|facebook|twitter|instagram|'
    r'pinterest|terabox|audius|wikimedia|openverse|innertube|ytdl|downloader)\b',
  );
  static final _fitur = RegExp(
    r'\b(fitur|search|pencarian|player|upload|tambah|add|support|mode|quality|'
    r'resolusi|episode|status)\b',
  );
}

/// One line of "what changed", tagged with the part of the app it touches.
class UpdateChange {
  const UpdateChange({required this.kind, required this.text});

  final UpdateKind kind;
  final String text;

  factory UpdateChange.fromJson(Map<String, dynamic> json) => UpdateChange(
        kind: UpdateKind.parse(json['kind']?.toString()),
        text: json['text']?.toString().trim() ?? '',
      );

  /// A note from an old manifest (plain string): the kind is guessed.
  factory UpdateChange.fromNote(String note) =>
      UpdateChange(kind: UpdateKind.infer(note), text: note.trim());
}

/// Metadata published next to every release APK as `latest.json`.
class UpdateInfo {
  const UpdateInfo({
    required this.versionCode,
    required this.versionName,
    required this.apkUrl,
    required this.sha256,
    this.abis = const {},
    this.bytes = 0,
    this.changes = const [],
  });

  final int versionCode;
  final String versionName;

  /// Universal/full APK — the fallback for clients that predate `abis`.
  final String apkUrl;
  final String sha256;

  /// Size of the universal APK (0 when the manifest does not say).
  final int bytes;

  /// What changed in this release, labelled by area (TAMPILAN / API / FIX / …).
  /// Built from `changes` when the manifest has it, else from the plain `notes`
  /// list that releases up to 1.8.2 published.
  final List<UpdateChange> changes;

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
    // `changes` is the labelled list (kind + text); `notes` is what releases
    // up to 1.8.2 published as plain strings and is still honoured.
    final changes = <UpdateChange>[];
    final rawChanges = json['changes'];
    if (rawChanges is List) {
      for (final c in rawChanges) {
        if (c is Map) {
          final change = UpdateChange.fromJson(c.cast<String, dynamic>());
          if (change.text.isNotEmpty) changes.add(change);
        } else if (c is String && c.trim().isNotEmpty) {
          changes.add(UpdateChange.fromNote(c));
        }
      }
    }
    if (changes.isEmpty) {
      final rawNotes = json['notes'];
      if (rawNotes is List) {
        for (final n in rawNotes) {
          final line = n?.toString().trim() ?? '';
          if (line.isNotEmpty) changes.add(UpdateChange.fromNote(line));
        }
      }
    }
    return UpdateInfo(
      versionCode: (json['versionCode'] as num?)?.toInt() ?? 0,
      versionName: json['versionName']?.toString() ?? '',
      apkUrl: json['apkUrl']?.toString() ?? '',
      sha256: json['sha256']?.toString() ?? '',
      abis: abis,
      bytes: _bytesOf(json),
      changes: changes,
    );
  }

  /// The APK matching this device, or null when the manifest has no split for
  /// it (in which case the universal APK is used).
  AbiAsset? get forThisDevice => abis[Updater.deviceAbi];

  /// Bytes the user will actually download for this device.
  String get downloadUrl => forThisDevice?.url.isNotEmpty == true
      ? forThisDevice!.url
      : apkUrl;

  /// Size of the file [downloadUrl] points at, 0 when unknown.
  int get downloadBytes {
    final split = forThisDevice?.bytes ?? 0;
    return split > 0 ? split : bytes;
  }

  /// Delta published for this device that matches the installed build.
  AbiPatch? get patchForThisDevice => patchFor(Updater.installedCode);

  /// The delta that rebuilds this release from [installedCode], if any.
  AbiPatch? patchFor(int installedCode) =>
      forThisDevice?.patchFrom(installedCode);

  /// Whether a delta exists AND was generated from the build that is installed.
  bool patchApplies(int installedCode) => patchFor(installedCode) != null;

  /// Bytes the update will really cost on this device: the delta when it
  /// applies, otherwise the full APK.
  int bytesFor(int installedCode) {
    final patch = patchFor(installedCode);
    if (patch != null && patch.bytes > 0) {
      return patch.bytes;
    }
    return downloadBytes;
  }

  /// `2,1 MB` for a delta, `19,3 MB` for a full APK.
  String sizeLabelFor(int installedCode) =>
      Updater.formatBytes(bytesFor(installedCode));

  /// `1,2 MB` — the number shown in the popup so a tiny UI-only patch is
  /// obviously a tiny download. Empty when the manifest has no size.
  String get downloadSizeLabel => Updater.formatBytes(downloadBytes);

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
  /// Manifest sources, tried in order: our mirror first, then GitHub's own
  /// release. A custom `UPDATE_URL` (tests, a self-hosted mirror) replaces both.
  static List<String> get bases {
    if (_kBaseOverride.isNotEmpty) {
      return [_kBaseOverride.replaceAll(RegExp(r'/+$'), '')];
    }
    return [
      _kServerBase.replaceAll(RegExp(r'/+$'), ''),
      'https://github.com/$_kRepo/releases/latest/download',
    ];
  }

  /// Backwards-compatible single base (the first source).
  static String get base => bases.first;

  /// Minimum gap between automatic checks (launch / back-to-foreground). A
  /// release published while the app sits in the background shows up the next
  /// time it is opened, without hammering GitHub on every resume.
  static const Duration autoCheckInterval = Duration(minutes: 10);

  /// `1,2 MB` / `840 KB`. Empty for an unknown (0) size, so callers can omit it.
  static String formatBytes(int bytes) {
    if (bytes <= 0) return '';
    const kb = 1024;
    if (bytes < kb) return '$bytes B';
    if (bytes < kb * kb) return '${(bytes / kb).round()} KB';
    final mb = bytes / (kb * kb);
    final text = mb >= 100 ? mb.toStringAsFixed(0) : mb.toStringAsFixed(1);
    return '${text.replaceAll('.', ',')} MB';
  }

  /// Test hook: force the ABI used for manifest lookups.
  @visibleForTesting
  static String? abiOverride;

  /// versionCode of the running build, filled by [check]. The update dialog
  /// needs it to pick the delta that matches this install.
  static int installedCode = 0;

  /// Android ABI name for this build, matching the keys in `latest.json`.
  /// Releases are split per ABI, so the update download only carries the
  /// native libraries this device actually runs.
  static String get deviceAbi {
    if (abiOverride != null) return abiOverride!;
    try {
      final name = Abi.current().toString();
      debugPrint('ZaveDown: Abi.current() = "$name"');
      return abiKeyFor(name);
    } catch (e) {
      debugPrint('ZaveDown: Abi.current() threw -> $e');
    }
    return '';
  }

  /// Maps the Dart ABI string onto the key `latest.json` publishes.
  ///
  /// `dart:ffi` spells it `<os>_<arch>` — `android_arm64`, `android_x64` — not
  /// the enum-style `androidArm64`. Matching only the enum name made
  /// [deviceAbi] empty on every Android phone, so the manifest lookup always
  /// missed the split: the dialog offered the 19,5 MB universal APK and no
  /// bsdiff delta was ever used. Both spellings are accepted here.
  @visibleForTesting
  static String abiKeyFor(String abi) {
    final s = abi.toLowerCase().replaceAll(RegExp(r'[_-]'), '');
    if (s.endsWith('androidarm64')) return 'arm64-v8a';
    if (s.endsWith('androidx64')) return 'x86_64';
    if (s.endsWith('androidarm')) return 'armeabi-v7a';
    if (s.endsWith('androidia32')) return 'x86';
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

  /// `1.7.0` / `v1.7` / `2.0.0-beta` -> `[1, 7, 0]`. Null when unparseable.
  static List<int>? parseVersion(String raw) {
    final cleaned = raw.trim().replaceFirst(RegExp(r'^[vV]'), '');
    final m = RegExp(r'^(\d+(?:\.\d+)*)').firstMatch(cleaned);
    if (m == null) return null;
    return m.group(1)!.split('.').map((p) => int.tryParse(p) ?? 0).toList();
  }

  /// Semver-ish compare: `<0` when [a] is older, `0` when equal.
  static int compareVersions(String a, String b) {
    final pa = parseVersion(a);
    final pb = parseVersion(b);
    if (pa == null || pb == null) return 0;
    final len = pa.length > pb.length ? pa.length : pb.length;
    for (var i = 0; i < len; i++) {
      final x = i < pa.length ? pa[i] : 0;
      final y = i < pb.length ? pb[i] : 0;
      if (x != y) return x < y ? -1 : 1;
    }
    return 0;
  }

  /// Whether [info] is a newer build than what is installed.
  ///
  /// The version NAME is the authority: `--split-per-abi` rewrites each APK's
  /// versionCode (base + ABI offset), and on a device where the ABI cannot be
  /// resolved the app would compare the universal code (10700) against its own
  /// split code (12700) and wrongly conclude "already up to date" — exactly the
  /// bug that kept 1.6.0 phones from seeing 1.7.0. The versionCode is only a
  /// tie-breaker when both names are equal.
  @visibleForTesting
  static bool isNewer(
    UpdateInfo info, {
    required String installedName,
    required int installedCode,
  }) {
    final byName = compareVersions(info.versionName, installedName);
    if (byName != 0) return byName > 0;

    // Same name (e.g. a rebuild that only bumped the build number): only trust
    // the code when the manifest actually knows this device's split.
    if (deviceAbi.isNotEmpty && info.forThisDevice == null) return false;
    return info.versionCodeForThisDevice > installedCode;
  }

  /// Query-param timestamp so no proxy/CDN hands back a stale manifest.
  static String _bust(String url) {
    final sep = url.contains('?') ? '&' : '?';
    return '$url${sep}t=${DateTime.now().millisecondsSinceEpoch}';
  }

  /// Fetches the manifest and returns non-null only when a NEWER build exists.
  ///
  /// Two independent sources are consulted: `latest.json` next to the release
  /// (fast, carries SHA-256 + per-ABI codes) and the GitHub releases API (works
  /// even when a release forgot to upload the manifest). A newer tag on either
  /// one is enough to offer the update.
  static Future<UpdateInfo?> check() async {
    final installedName = await installedVersionName();
    final installedCode = await installedVersionCode();
    Updater.installedCode = installedCode;

    UpdateInfo? manifest;
    Object? manifestError;
    try {
      manifest = await _manifest();
    } on Exception catch (e) {
      manifestError = e;
    }

    if (manifest != null &&
        isNewer(manifest,
            installedName: installedName, installedCode: installedCode)) {
      return manifest;
    }

    // `latest.json` missing/stale → fall back to the API's latest tag.
    try {
      final api = await _fromApi();
      if (api != null &&
          isNewer(api,
              installedName: installedName, installedCode: installedCode)) {
        return api;
      }
    } on Exception catch (e) {
      debugPrint('ZaveDown: releases API fallback failed -> $e');
    }

    if (manifest == null && manifestError != null) {
      throw manifestError is UpdateError
          ? manifestError
          : UpdateError('Gagal cek update: $manifestError');
    }
    return null;
  }

  /// Fetches the manifest from the first source that answers with a usable
  /// one: our mirror, then the GitHub release. Each source is independent, so a
  /// broken mirror degrades to the old (slower) path instead of breaking
  /// updates.
  static Future<UpdateInfo> _manifest() async {
    Object? lastError;
    for (final source in bases) {
      try {
        return await _manifestFrom(source);
      } on UpdateError catch (e) {
        lastError = e;
        debugPrint('ZaveDown: manifest $source gagal -> $e');
      }
    }
    throw lastError is UpdateError
        ? lastError
        : UpdateError('Gagal cek update');
  }

  static Future<UpdateInfo> _manifestFrom(String source) async {
    http.Response res;
    try {
      res = await http
          .get(Uri.parse(_bust('$source/latest.json')), headers: _headers)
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
    if (info.downloadUrl.isEmpty) {
      throw UpdateError('Manifest tidak berisi apkUrl');
    }
    return info;
  }

  /// Latest GitHub release, used when the manifest is absent or out of date.
  static Future<UpdateInfo?> _fromApi() async {
    if (_kBaseOverride.isNotEmpty) return null; // custom mirror: no GitHub API
    final res = await http.get(
      Uri.parse('https://api.github.com/repos/$_kRepo/releases/latest'),
      headers: {..._headers, 'Accept': 'application/vnd.github+json'},
    ).timeout(const Duration(seconds: 20));
    if (res.statusCode != 200) return null;

    final json = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    final name = (json['tag_name'] ?? '').toString().replaceFirst(RegExp(r'^[vV]'), '');
    if (parseVersion(name) == null) return null;

    final assets = (json['assets'] as List?) ?? const [];
    String? urlFor(String needle) {
      for (final a in assets) {
        if (a is! Map) continue;
        final assetName = (a['name'] ?? '').toString();
        if (assetName.contains(needle)) {
          final url = (a['browser_download_url'] ?? '').toString();
          if (url.isNotEmpty) return url;
        }
      }
      return null;
    }

    int sizeFor(String needle) {
      for (final a in assets) {
        if (a is! Map) continue;
        if ((a['name'] ?? '').toString().contains(needle)) {
          return (a['size'] as num?)?.toInt() ?? 0;
        }
      }
      return 0;
    }

    final universal = urlFor('zavedown.apk') ?? urlFor('arm64-v8a');
    if (universal == null) return null;

    final abis = <String, AbiAsset>{};
    for (final abi in const ['arm64-v8a', 'armeabi-v7a', 'x86_64']) {
      final url = urlFor('zavedown-$abi.apk');
      if (url != null) {
        abis[abi] = AbiAsset(
          url: url,
          sha256: '',
          bytes: sizeFor('zavedown-$abi.apk'),
        );
      }
    }

    return UpdateInfo(
      versionCode: 0,
      versionName: name,
      apkUrl: universal,
      sha256: '',
      abis: abis,
      bytes: sizeFor('zavedown.apk'),
    );
  }

  /// Downloads the APK for this device's ABI into the cache dir, reporting
  /// 0..1 progress, and refuses a truncated/corrupt file via SHA-256.
  static Future<File> download(
    UpdateInfo info, {
    void Function(double progress)? onProgress,
    void Function(String stage)? onStage,
  }) async {
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/zavedown-update.apk');
    onStage?.call('Mengunduh APK');
    await _fetchTo(
      info.downloadUrl,
      file,
      onProgress: onProgress,
      expectedSha: info.downloadSha,
    );
    return file;
  }

  /// The whole update flow: try the small delta first, fall back to the full
  /// APK when it cannot be applied (different base build, patcher failure,
  /// corrupt patch). Returns a complete, verified APK ready to install.
  static Future<File> fetchUpdate(
    UpdateInfo info, {
    void Function(double progress)? onProgress,
    void Function(String stage)? onStage,
  }) async {
    final code = installedCode == 0 ? await installedVersionCode() : installedCode;
    final patch = info.patchFor(code);
    if (patch != null) {
      final dir = await getTemporaryDirectory();
      final patchFile = File('${dir.path}/zavedown-update.bsdiff');
      final apk = File('${dir.path}/zavedown-update.apk');
      try {
        onStage?.call('Mengunduh patch ${Updater.formatBytes(patch.bytes)}');
        await _fetchTo(
          patch.url,
          patchFile,
          onProgress: onProgress,
          expectedSha: patch.sha256,
        );

        final base = await ApkPatch.installedApkPath();
        if (base == null) throw const PatchError('APK terpasang tidak terbaca');

        onStage?.call('Memasang patch');
        if (await apk.exists()) await apk.delete();
        final out = await ApkPatch.apply(
          base: base,
          patch: patchFile.path,
          output: apk.path,
        );
        final digest = sha256.convert(await File(out).readAsBytes()).toString();
        if (info.downloadSha.isNotEmpty &&
            digest.toLowerCase() != info.downloadSha.toLowerCase()) {
          await File(out).delete();
          throw UpdateError('Hasil patch tidak cocok (SHA-256)');
        }
        await _quietDelete(patchFile);
        return File(out);
      } catch (e) {
        debugPrint('ZaveDown: update lewat patch gagal -> $e — pakai APK penuh');
        await _quietDelete(patchFile);
      }
    }
    return download(info, onProgress: onProgress, onStage: onStage);
  }

  /// Streams [url] into [file], optionally verifying its SHA-256.
  static Future<void> _fetchTo(
    String url,
    File file, {
    void Function(double progress)? onProgress,
    String expectedSha = '',
  }) async {
    if (await file.exists()) await file.delete();

    final req = http.Request('GET', Uri.parse(url));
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
    try {
      await for (final chunk in res.stream) {
        sink.add(chunk);
        received += chunk.length;
        if (total > 0 && onProgress != null) onProgress(received / total);
      }
      await sink.flush();
    } finally {
      await sink.close();
    }

    if (received == 0) {
      await _quietDelete(file);
      throw UpdateError('Unduhan kosong');
    }
    if (expectedSha.isNotEmpty) {
      final digest = sha256.convert(await file.readAsBytes()).toString();
      if (digest.toLowerCase() != expectedSha.toLowerCase()) {
        await _quietDelete(file);
        throw UpdateError('File rusak (SHA-256 tidak cocok)');
      }
    }
  }

  static Future<void> _quietDelete(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {}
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
