import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:zavedown/services/config.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('popup pengembangan maksimal sekali per 24 jam', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final config = await AppConfig.load();

    // Instalasi baru: tampil sekali.
    expect(config.devNoticeDue, isTrue);

    // Setelah ditandai: jangan tampil lagi dalam 24 jam.
    await config.markDevNoticeShown();
    expect(config.devNoticeDue, isFalse);

    // Lewat 24 jam: boleh tampil lagi.
    final dayAgo = DateTime.now()
        .subtract(const Duration(hours: 24, minutes: 1))
        .millisecondsSinceEpoch;
    await prefs.setInt('dev_notice_at', dayAgo);
    final reloaded = await AppConfig.load();
    expect(reloaded.devNoticeDue, isTrue);
  });

  test('instalasi lama dengan flag seen tidak menampilkan popup lagi', () async {
    SharedPreferences.setMockInitialValues({'dev_notice_seen': true});
    final config = await AppConfig.load();
    expect(config.devNoticeDue, isFalse);
  });
}
