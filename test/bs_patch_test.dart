import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zavedown/services/bs_patch.dart';

/// The fixture is a real `bsdiff old new patch` triple (33 KB -> 34 KB, patch
/// 297 B) captured from the same generator CI uses, so this test covers the
/// actual patch format the app downloads — not a hand-rolled imitation.
void main() {
  final fixture = jsonDecode(
    File('test/fixtures/bspatch_sample.json').readAsStringSync(),
  ) as Map<String, dynamic>;

  late Directory tmp;
  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('bspatch-test');
  });
  tearDown(() async {
    if (await tmp.exists()) await tmp.delete(recursive: true);
  });

  test('rebuilds the new file byte-for-byte from old + patch', () async {
    final oldFile = File('${tmp.path}/old.bin')
      ..writeAsBytesSync(base64Decode(fixture['old_b64'] as String));
    final patchFile = File('${tmp.path}/new.delta')
      ..writeAsBytesSync(base64Decode(fixture['patch_b64'] as String));
    final outFile = File('${tmp.path}/new.bin');

    await BsPatch.apply(oldFile: oldFile, patchFile: patchFile, outFile: outFile);

    final rebuilt = await outFile.readAsBytes();
    expect(rebuilt.length, fixture['new_size']);
    expect(sha256.convert(rebuilt).toString(), fixture['new_sha256']);
  });

  test('a corrupted patch is rejected instead of writing garbage', () async {
    final oldFile = File('${tmp.path}/old.bin')
      ..writeAsBytesSync(base64Decode(fixture['old_b64'] as String));
    final broken = base64Decode(fixture['patch_b64'] as String);
    broken[0] = 0; // breaks the BSDIFF40 signature
    final patchFile = File('${tmp.path}/bad.delta')..writeAsBytesSync(broken);

    expect(
      () => BsPatch.apply(
        oldFile: oldFile,
        patchFile: patchFile,
        outFile: File('${tmp.path}/out.bin'),
      ),
      throwsA(isA<PatchError>()),
    );
  });
}
