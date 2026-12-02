import 'dart:convert';
import 'dart:io';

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

  test('nama Abi dart:ffi dipetakan ke kunci abis di manifest', () {
    // dart:ffi memakai `<os>_<arch>`; versi lama cuma cocok `androidArm64`
    // sehingga deviceAbi kosong di semua HP dan update selalu APK penuh.
    expect(Updater.abiKeyFor('android_arm64'), 'arm64-v8a');
    expect(Updater.abiKeyFor('android_arm'), 'armeabi-v7a');
    expect(Updater.abiKeyFor('android_x64'), 'x86_64');
    expect(Updater.abiKeyFor('android_ia32'), 'x86');
    // Ejaan gaya lama tetap diterima.
    expect(Updater.abiKeyFor('androidArm64'), 'arm64-v8a');
    expect(Updater.abiKeyFor('androidArm'), 'armeabi-v7a');
    // OS/arsitektur yang tidak punya split -> fallback APK universal.
    expect(Updater.abiKeyFor('linux_x64'), '');
    expect(Updater.abiKeyFor('android_riscv64'), '');
    expect(Updater.abiKeyFor(''), '');
  });

  test('manifest dicoba dari mirror sendiri dulu, GitHub jadi cadangan', () {
    // Server sendiri cepat dan menyajikan delta; kalau mati, app tetap bisa
    // update dari release GitHub (APK penuh, tanpa patch).
    expect(Updater.bases.first, 'https://zavedown.zavedya.id');
    expect(Updater.bases.last,
        'https://github.com/zavedyaid/zavedown/releases/latest/download');
    expect(Updater.base, Updater.bases.first);
  });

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

  // Regression: a 1.6.0 phone whose ABI lookup failed compared the universal
  // code (10700) against its own split code (12600) and answered "already up to
  // date" — the app never offered 1.7.0.
  test('a newer versionName wins even when the code is smaller', () {
    final info = UpdateInfo.fromJson(<String, dynamic>{
      'versionCode': 10700,
      'versionName': '1.7.0',
      'apkUrl': 'https://example.test/zavedown.apk',
      'sha256': 'x',
      'abis': {
        'arm64-v8a': {
          'url': 'https://example.test/zavedown-arm64-v8a.apk',
          'sha256': 'y',
          'versionCode': 12700,
        },
      },
    });

    Updater.abiOverride = 'arm64-v8a';
    expect(
      Updater.isNewer(info, installedName: '1.6.0', installedCode: 12600),
      isTrue,
    );

    // ABI unknown: the code is the universal one (10700 < 12600), but the name
    // still proves 1.7.0 > 1.6.0.
    Updater.abiOverride = '';
    expect(
      Updater.isNewer(info, installedName: '1.6.0', installedCode: 12600),
      isTrue,
    );
  });

  test('the same version is not an update, higher code or not', () {
    final info = UpdateInfo.fromJson(<String, dynamic>{
      'versionCode': 10700,
      'versionName': '1.7.0',
      'apkUrl': 'https://example.test/zavedown.apk',
      'sha256': 'x',
    });
    Updater.abiOverride = 'arm64-v8a';
    expect(
      Updater.isNewer(info, installedName: '1.7.0', installedCode: 10700),
      isFalse,
    );
  });

  test('a build-number-only rebuild of the same version still updates', () {
    final info = UpdateInfo.fromJson(<String, dynamic>{
      'versionCode': 10701,
      'versionName': '1.7.0',
      'apkUrl': 'https://example.test/zavedown.apk',
      'sha256': 'x',
      'abis': {
        'arm64-v8a': {
          'url': 'https://example.test/zavedown-arm64-v8a.apk',
          'sha256': 'y',
          'versionCode': 12701,
        },
      },
    });
    Updater.abiOverride = 'arm64-v8a';
    expect(
      Updater.isNewer(info, installedName: '1.7.0', installedCode: 12700),
      isTrue,
    );
    // A manifest that does not describe this device's split must not tempt the
    // app into comparing a split code with the universal one.
    expect(
      Updater.isNewer(info, installedName: '1.7.0', installedCode: 12701),
      isFalse,
    );
  });

  test('version parsing tolerates a v-prefix and short forms', () {
    expect(Updater.compareVersions('1.7', '1.7.0'), 0);
    expect(Updater.compareVersions('v1.8.0', '1.7.9'), greaterThan(0));
    expect(Updater.compareVersions('1.10.0', '1.9.0'), greaterThan(0));
    expect(Updater.parseVersion('nope'), isNull);
  });

  // The popup must say how big the update actually is and label each change by
  // area (TAMPILAN / API / FIX) — a "tampilan" patch should not look like a
  // mystery download.
  test('manifest size and changes drive the update popup', () {
    Updater.abiOverride = 'arm64-v8a';
    final info = UpdateInfo.fromJson(<String, dynamic>{
      'versionCode': 10803,
      'versionName': '1.8.3',
      'apkUrl': 'https://example.test/zavedown.apk',
      'sha256': 'x',
      'size': 19919701,
      'changes': [
        {'kind': 'tampilan', 'text': 'popup update + ukuran'},
        {'kind': 'api', 'text': 'fix tiktok resolver'},
        {'kind': 'fix', 'text': ''}, // empty text is dropped
      ],
      'abis': {
        'arm64-v8a': {
          'url': 'https://example.test/zavedown-arm64-v8a.apk',
          'sha256': 'y',
          'versionCode': 12803,
          'size': 1048576,
        },
      },
    });

    // The per-ABI size wins: that is the file this phone downloads.
    expect(info.downloadBytes, 1048576);
    expect(info.downloadSizeLabel, '1,0 MB');
    expect(info.changes.map((c) => c.kind), [UpdateKind.tampilan, UpdateKind.api]);
    expect(info.changes.first.text, 'popup update + ukuran');
    expect(Updater.formatBytes(19919701), '19,0 MB');
    expect(Updater.formatBytes(840 * 1024), '840 KB');
    expect(Updater.formatBytes(0), isEmpty);

    // An older manifest without size/changes still parses.
    Updater.abiOverride = 'x86_64';
    final legacy = UpdateInfo.fromJson(<String, dynamic>{
      'versionCode': 10800,
      'versionName': '1.8.0',
      'apkUrl': 'https://example.test/zavedown.apk',
      'sha256': 'x',
    });
    expect(legacy.downloadSizeLabel, isEmpty);
    expect(legacy.changes, isEmpty);
  });

  // Releases up to 1.8.2 only published `notes` as plain strings; the popup
  // still labels them, guessed from the commit subject.
  test('plain notes fall back to inferred kinds', () {
    Updater.abiOverride = 'arm64-v8a';
    final info = UpdateInfo.fromJson(<String, dynamic>{
      'versionCode': 10802,
      'versionName': '1.8.2',
      'apkUrl': 'https://example.test/zavedown.apk',
      'sha256': 'x',
      'notes': [
        'feat(update): popup sebut ukuran download',
        'fix(api): resolver tiktok balik normal',
        'fix(ci): checkout full history',
        'ZaveDown 1.8.1: upload Status HD di app',
        'fitur besar — YouTube bersuara, cari TikTok/YouTube/Pinterest',
      ],
    });

    expect(info.changes.map((c) => c.kind), [
      UpdateKind.tampilan,
      UpdateKind.api,
      UpdateKind.internal,
      UpdateKind.fitur,
      // Mentions both the feature side and the platforms: a feature release,
      // not an "API" one.
      UpdateKind.fitur,
    ]);
  });

  // A delta only applies to the exact build it was generated from; anything
  // else must fall back to the full APK instead of producing a corrupt install.
  test('a delta is used only from the build it was generated from', () {
    Updater.abiOverride = 'arm64-v8a';
    final info = UpdateInfo.fromJson(<String, dynamic>{
      'versionCode': 10805,
      'versionName': '1.8.5',
      'apkUrl': 'https://example.test/zavedown.apk',
      'sha256': 'newapk',
      'size': 20000000,
      'abis': {
        'arm64-v8a': {
          'url': 'https://example.test/zavedown-arm64-v8a.apk',
          'sha256': 'newapk-arm64',
          'versionCode': 12805,
          'size': 20000000,
          'patch': {
            'url': 'https://example.test/zavedown-arm64-v8a.bsdiff',
            'sha256': 'delta',
            'size': 2100000,
            'fromVersionCode': 12804,
          },
        },
      },
    });

    expect(info.patchApplies(12804), isTrue);
    expect(info.bytesFor(12804), 2100000);
    expect(info.sizeLabelFor(12804), '2,0 MB');

    // Older install: no delta for it, so the whole APK is downloaded.
    expect(info.patchApplies(12803), isFalse);
    expect(info.bytesFor(12803), 20000000);
    expect(info.sizeLabelFor(12803), '19,1 MB');
  });

  test('a manifest without a patch still updates the old way', () {
    Updater.abiOverride = 'arm64-v8a';
    final info = UpdateInfo.fromJson(<String, dynamic>{
      'versionCode': 10805,
      'versionName': '1.8.5',
      'apkUrl': 'https://example.test/zavedown.apk',
      'sha256': 'aaa',
      'abis': {
        'arm64-v8a': {
          'url': 'https://example.test/zavedown-arm64-v8a.apk',
          'versionCode': 12805,
          'size': 20000000,
        },
      },
    });

    expect(info.patchForThisDevice, isNull);
    expect(info.patchApplies(12804), isFalse);
    expect(info.bytesFor(12804), 20000000);
  });

  // CI publishes a delta for each of the last few releases, so a user who
  // skipped a version still downloads ~2 MB instead of the whole APK.
  test('several deltas: the one matching the installed build is used', () {
    Updater.abiOverride = 'arm64-v8a';
    final info = UpdateInfo.fromJson(<String, dynamic>{
      'versionCode': 10806,
      'versionName': '1.8.6',
      'apkUrl': 'https://example.test/zavedown.apk',
      'sha256': 'apk',
      'size': 20000000,
      'abis': {
        'arm64-v8a': {
          'url': 'https://example.test/zavedown-arm64-v8a.apk',
          'sha256': 'apk-arm64',
          'versionCode': 12806,
          'size': 20000000,
          'patches': [
            {
              'url': 'https://example.test/from-12805.bsdiff',
              'sha256': 'd5',
              'size': 2100000,
              'fromVersionCode': 12805,
            },
            {
              'url': 'https://example.test/from-12804.bsdiff',
              'sha256': 'd4',
              'size': 2400000,
              'fromVersionCode': 12804,
            },
          ],
        },
      },
    });

    expect(info.patchFor(12805)!.url, endsWith('from-12805.bsdiff'));
    expect(info.bytesFor(12805), 2100000);
    expect(info.patchFor(12804)!.url, endsWith('from-12804.bsdiff'));
    expect(info.bytesFor(12804), 2400000);
    // Not the build any delta was made from: full APK.
    expect(info.patchApplies(12803), isFalse);
    expect(info.bytesFor(12803), 20000000);
    // `patch` still points at the newest base for old clients.
    expect(info.forThisDevice!.patch!.fromVersionCode, 12805);
  });

  // Manifests from 1.8.5 and earlier have one `patch` object; reading both
  // shapes must not duplicate the delta.
  test('legacy single patch is merged into the patches list once', () {
    Updater.abiOverride = 'arm64-v8a';
    final info = UpdateInfo.fromJson(<String, dynamic>{
      'versionCode': 10805,
      'versionName': '1.8.5',
      'apkUrl': 'https://example.test/zavedown.apk',
      'sha256': 'apk',
      'abis': {
        'arm64-v8a': {
          'url': 'https://example.test/zavedown-arm64-v8a.apk',
          'versionCode': 12805,
          'patches': [
            {'url': 'https://example.test/a.bsdiff', 'size': 10, 'fromVersionCode': 12804},
          ],
          'patch': {'url': 'https://example.test/a.bsdiff', 'size': 10, 'fromVersionCode': 12804},
        },
      },
    });

    expect(info.forThisDevice!.patches, hasLength(1));
    expect(info.patchApplies(12804), isTrue);
  });

  // The manifest the v1.8.0 release actually published. Both stuck phones
  // (1.6.0 and 1.7.0) must see the update, on every ABI.
  test('real 1.8.0 manifest upgrades both 1.6.0 and 1.7.0 installs', () {
    final raw = jsonDecode(File('test/fixtures/latest-1.8.0.json').readAsStringSync())
        as Map<String, dynamic>;
    final info = UpdateInfo.fromJson(raw);

    for (final abi in const ['arm64-v8a', 'armeabi-v7a', 'x86_64']) {
      Updater.abiOverride = abi;
      final split = info.forThisDevice!.versionCode;
      for (final name in const ['1.6.0', '1.7.0']) {
        expect(
          Updater.isNewer(info, installedName: name, installedCode: split - 100),
          isTrue,
          reason: '$abi: installed $name harus lihat update',
        );
      }
      expect(
        Updater.isNewer(info, installedName: '1.8.0', installedCode: split),
        isFalse,
        reason: '$abi: 1.8.0 sudah terbaru',
      );
    }
  });
}
