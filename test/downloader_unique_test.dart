import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zavedown/services/downloader.dart';

/// Dua unduhan berbeda tidak boleh berakhir di satu file.
///
/// Nama file cuma judul + kualitas, dan judul itu sering kembar — setiap foto
/// Pinterest hasil satu pencarian berjudul sama. Dulu unduhan kedua menimpa
/// yang pertama, jadi yang tersimpan cuma yang terakhir.
void main() {
  test('unduhan kedua dan ketiga dapat akhiran -2, -3', () {
    final dir = Directory.systemTemp.createTempSync('zavedown-dl-');
    addTearDown(() => dir.deleteSync(recursive: true));

    final first = FileDownloader.uniqueFile(dir, 'pinterest-kucing.jpg');
    expect(first.path, endsWith('/pinterest-kucing.jpg'));
    first.writeAsStringSync('satu');

    final second = FileDownloader.uniqueFile(dir, 'pinterest-kucing.jpg');
    expect(second.path, endsWith('/pinterest-kucing-2.jpg'));
    second.writeAsStringSync('dua');

    final third = FileDownloader.uniqueFile(dir, 'pinterest-kucing.jpg');
    expect(third.path, endsWith('/pinterest-kucing-3.jpg'));

    // Nama yang belum dipakai tidak diberi akhiran.
    expect(FileDownloader.uniqueFile(dir, 'lain.png').path, endsWith('/lain.png'));

    // File lama tetap utuh.
    expect(File(first.path).readAsStringSync(), 'satu');
    expect(File(second.path).readAsStringSync(), 'dua');
  });

  test('nama tanpa ekstensi tetap unik', () {
    final dir = Directory.systemTemp.createTempSync('zavedown-dl-');
    addTearDown(() => dir.deleteSync(recursive: true));

    File('${dir.path}/klip').writeAsStringSync('a');
    expect(FileDownloader.uniqueFile(dir, 'klip').path, endsWith('/klip-2'));
  });
}
