// Device-only check for the in-app TikTok search screen: a WebView must mount
// and survive the real page (network errors land on the retry view, they must
// not crash the app).
//
//   flutter test integration_test/tiktok_browse_test.dart -d <device>
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:zavedown/screens/tiktok_browse_screen.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('search page mounts a WebView and keeps the hint', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: TikTokBrowseScreen(query: 'kucing lucu'),
    ));
    await tester.pump();
    expect(find.byType(WebViewWidget), findsOneWidget);
    expect(find.textContaining('Ketuk video'), findsOneWidget);

    // Give the web view time to load (or to fail over to the retry view).
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
    expect(tester.takeException(), isNull);
    expect(
      find.byType(WebViewWidget).evaluate().isNotEmpty ||
          find.textContaining('TikTok tidak bisa dibuka').evaluate().isNotEmpty,
      isTrue,
    );
  });
}
