import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zavedown/core/theme.dart';
import 'package:zavedown/screens/update_screen.dart';
import 'package:zavedown/services/updater.dart';

/// The update popup has to stay readable on a small phone: five labelled
/// changes, the per-ABI size and the buttons all at once.
void main() {
  tearDown(() => Updater.abiOverride = null);

  testWidgets('labels each change and shows the size for this ABI', (
    tester,
  ) async {
    Updater.abiOverride = 'arm64-v8a';
    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final info = UpdateInfo.fromJson(<String, dynamic>{
      'versionCode': 10803,
      'versionName': '1.8.3',
      'apkUrl': 'https://example.test/zavedown.apk',
      'sha256': 'x',
      'changes': [
        {'kind': 'tampilan', 'text': 'popup update sebut ukuran + perubahan'},
        {'kind': 'api', 'text': 'resolver tiktok balik normal'},
        {'kind': 'fix', 'text': 'picker video native'},
        {'kind': 'fitur', 'text': 'pencarian foto Wikimedia'},
        {'kind': 'internal', 'text': 'workflow rilis rapih'},
        {'kind': 'fix', 'text': 'baris keenam tidak ditampilkan'},
      ],
      'abis': {
        'arm64-v8a': {
          'url': 'https://example.test/zavedown-arm64-v8a.apk',
          'sha256': 'y',
          'versionCode': 12803,
          'size': 20133561,
        },
      },
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: ZavTheme.light(),
        home: Scaffold(body: UpdateDialog(info: info)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('TAMPILAN'), findsOneWidget);
    expect(find.text('API'), findsOneWidget);
    expect(find.text('FIX'), findsOneWidget);
    expect(find.text('FITUR'), findsOneWidget);
    expect(find.text('INTERNAL'), findsOneWidget);
    // Only the first five notes are listed.
    expect(find.text('baris keenam tidak ditampilkan'), findsNothing);
    // Size + ABI of the file this phone downloads (tag and button label).
    expect(find.text('ARM64-V8A'), findsOneWidget);
    expect(find.text('UNDUH ±19,2 MB'), findsNWidgets(2));
    // Both actions are present and reachable.
    expect(find.text('NANTI'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
