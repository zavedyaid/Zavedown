import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:zavedown/core/theme.dart';
import 'package:zavedown/screens/compressor_screen.dart';
import 'package:zavedown/services/history_store.dart';

void main() {
  testWidgets('Kompres Gambar tampil walau galeri kosong', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final history = HistoryStore(prefs);

    await tester.pumpWidget(MaterialApp(
      theme: ZavTheme.light(),
      home: CompressorScreen(history: history),
    ));
    await tester.pump();

    expect(find.text('Belum ada foto di galeri'), findsOneWidget);
    expect(find.text('KOMPRES 0 FOTO'), findsOneWidget);
  });
}
