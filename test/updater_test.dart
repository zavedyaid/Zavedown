import 'package:flutter_test/flutter_test.dart';
import 'package:zavedown/services/updater.dart';

/// The manifest published next to a release. `--split-per-abi` gives every APK
/// its own versionCode (base + abi offset), so the per-ABI code — not the
/// top-level one — decides whether an update is offered.
const _manifest = {
  'versionCode': 10500,
  'versionName': '1.5.0',
  'apkUrl': 'https://example.test/zavedown.apk',
  'sha256': 'aaa',
  'abis': {
    'arm64-v8a': {
      'url': 'https://example.test/zavedown-arm64-v8a.apk',
      'sha256': 'bbb',
      'versionCode': 12500,
    },
    'armeabi-v7a': {
      'url': 'https://example.test/zavedown-armeabi-v7a.apk',
      'sha256': 'ccc',
      'versionCode': 11500,
    },
  },
};

void main() {
  tearDown(() => Updater.abiOverride = null);

  test('picks the APK and versionCode of this device ABI', () {
    Updater.abiOverride = 'arm64-v8a';
    final info = UpdateInfo.fromJson(Map<String, dynamic>.from(_manifest));

    expect(info.downloadUrl, endsWith('zavedown-arm64-v8a.apk'));
    expect(info.downloadSha, 'bbb');
    expect(info.versionCodeForThisDevice, 12500);

    Updater.abiOverride = 'armeabi-v7a';
    expect(info.downloadUrl, endsWith('zavedown-armeabi-v7a.apk'));
    expect(info.versionCodeForThisDevice, 11500);
  });

  test('falls back to the universal APK for an ABI with no split', () {
    Updater.abiOverride = 'x86_64';
    final info = UpdateInfo.fromJson(Map<String, dynamic>.from(_manifest));

    expect(info.downloadUrl, endsWith('zavedown.apk'));
    expect(info.downloadSha, 'aaa');
    expect(info.versionCodeForThisDevice, 10500);
  });

  test('a manifest without abis still works (old releases)', () {
    Updater.abiOverride = 'arm64-v8a';
    final info = UpdateInfo.fromJson(<String, dynamic>{
      'versionCode': 10400,
      'versionName': '1.4.0',
      'apkUrl': 'https://example.test/zavedown.apk',
      'sha256': 'zzz',
    });

    expect(info.abis, isEmpty);
    expect(info.versionCodeForThisDevice, 10400);
  });
}
