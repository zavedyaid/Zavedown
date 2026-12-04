import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:zavedown/core/theme.dart';
import 'package:zavedown/screens/tools_screen.dart';
import 'package:zavedown/services/config.dart';
import 'package:zavedown/services/download_manager.dart';
import 'package:zavedown/services/engine.dart';
import 'package:zavedown/services/history_store.dart';

void main() {
  testWidgets('Perkakas: ekstrak beberapa link dan preview nama file',
      (tester) async {
    // Layar tinggi supaya semua kartu tool ter-build sekali jalan.
    tester.view.physicalSize = const Size(1080, 4800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final config = await AppConfig.load();
    final history = HistoryStore(prefs);
    final manager = DownloadManager(history: history, prefs: prefs);

    await tester.pumpWidget(MaterialApp(
      theme: ZavTheme.light(),
      home: ToolsScreen(
        config: config,
        engine: DownloadEngine(),
        manager: manager,
        history: history,
      ),
    ));
    await tester.pump();

    expect(find.text('EKSTRAK LINK'), findsOneWidget);

    // Tempel teks dengan dua link, lalu tekan "Ambil link".
    await tester.enterText(find.byType(TextField).first,
        'https://youtu.be/abc https://vt.tiktok.com/ZS1/');
    await tester.pump();
    await tester.tap(find.text('AMBIL LINK'));
    await tester.pump();

    expect(find.text('2 link ditemukan'), findsOneWidget);
    expect(find.text('YouTube'), findsOneWidget);
    expect(find.text('TikTok'), findsOneWidget);

    // Tool nama file: karakter terlarang dibuang di preview.
    final nameField = find.byWidgetPredicate((w) =>
        w is TextField && w.decoration?.labelText == 'Judul dari platform');
    await tester.enterText(nameField, 'a/b:c*?');
    await tester.pump();
    expect(find.text('a b c.mp4'), findsOneWidget);

    manager.dispose();
  });
}
