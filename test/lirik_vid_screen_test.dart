import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zavedown/screens/lirik_vid_screen.dart';

void main() {
  testWidgets('studio lirik tampil dengan kolom cari + tombol render', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: LirikVidScreen()));
    await tester.pump();

    expect(find.text('LIRIK VID'), findsOneWidget);
    expect(find.text('CARI & AMBIL LIRIK'), findsOneWidget);
    expect(find.textContaining('transcript'), findsOneWidget);

    // Ngetik judul lagu tidak boleh melempar error, dan tombol X muncul.
    await tester.enterText(find.byType(TextField), 'bernadya');
    await tester.pump();
    expect(find.text('bernadya'), findsOneWidget);
  });
}
