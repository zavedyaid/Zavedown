// Verifies the pure-Dart bspatch against real release APKs:
//
//   dart run tool/verify_patch.dart <old.apk> <new.apk> <patch.bsdiff>
//
// Prints the SHA-256 of the rebuilt APK next to the new one's, so a mismatch is
// obvious. Used to prove the delta path before shipping it.
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:zavedown/services/bs_patch.dart';

Future<void> main(List<String> args) async {
  if (args.length != 3) {
    stderr.writeln('pakai: dart run tool/verify_patch.dart <old.apk> <new.apk> <patch>');
    exit(2);
  }
  final oldFile = File(args[0]);
  final newFile = File(args[1]);
  final patch = File(args[2]);
  final out = File('${Directory.systemTemp.path}/zavedown-patched.apk');

  final watch = Stopwatch()..start();
  await BsPatch.apply(oldFile: oldFile, patchFile: patch, outFile: out);
  watch.stop();

  final rebuilt = sha256.convert(await out.readAsBytes()).toString();
  final expected = sha256.convert(await newFile.readAsBytes()).toString();
  print('patch  : ${patch.lengthSync()} B');
  print('rebuilt: ${out.lengthSync()} B in ${watch.elapsedMilliseconds} ms');
  print('got    : $rebuilt');
  print('expect : $expected');
  print(rebuilt == expected ? 'OK — identik' : 'GAGAL — beda');
  await out.delete();
  exit(rebuilt == expected ? 0 : 1);
}
