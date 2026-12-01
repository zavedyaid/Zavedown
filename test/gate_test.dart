import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zavedown/core/ui.dart';
import 'package:zavedown/services/updater.dart';

/// The gate: while a newer build is pending, EVERY download entry point must
/// refuse to start and point the user at the update instead.
const _pending = UpdateInfo(
  versionCode: 10500,
  versionName: '1.5.0',
  apkUrl: 'https://example.test/zavedown.apk',
  sha256: 'x',
);

Widget _host({
  required VoidCallback onDownload,
  required VoidCallback onBlocked,
  bool busy = false,
}) =>
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: DownloadGateButton(
            busy: busy,
            onDownload: onDownload,
            onBlocked: onBlocked,
          ),
        ),
      ),
    );

void main() {
  tearDown(() => updateGate.value = null);

  testWidgets('downloads normally when no update is pending', (tester) async {
    updateGate.value = null;
    var downloads = 0;
    var blocked = 0;

    await tester.pumpWidget(
      _host(onDownload: () => downloads++, onBlocked: () => blocked++),
    );

    expect(find.text('Download'), findsOneWidget);
    expect(find.text('Update dulu'), findsNothing);

    await tester.tap(find.text('Download'));
    expect(downloads, 1);
    expect(blocked, 0);
  });

  testWidgets('refuses to download and offers the update instead', (tester) async {
    updateGate.value = _pending;
    var downloads = 0;
    var blocked = 0;

    await tester.pumpWidget(
      _host(onDownload: () => downloads++, onBlocked: () => blocked++),
    );

    expect(find.text('Update dulu'), findsOneWidget);
    expect(find.text('Download'), findsNothing);

    await tester.tap(find.text('Update dulu'));
    expect(downloads, 0, reason: 'a download must never start while blocked');
    expect(blocked, 1);
  });

  testWidgets('locks an already-open screen the moment an update appears',
      (tester) async {
    updateGate.value = null;
    var downloads = 0;
    var blocked = 0;

    await tester.pumpWidget(
      _host(onDownload: () => downloads++, onBlocked: () => blocked++),
    );
    expect(find.text('Download'), findsOneWidget);

    // The launch-time check resolves while the user is looking at the screen.
    updateGate.value = _pending;
    await tester.pump();

    expect(find.text('Update dulu'), findsOneWidget);
    await tester.tap(find.text('Update dulu'));
    expect(downloads, 0);
    expect(blocked, 1);
  });

  testWidgets('stays blocked but does nothing while a download is running',
      (tester) async {
    updateGate.value = null;
    var downloads = 0;
    var blocked = 0;

    await tester.pumpWidget(
      _host(onDownload: () => downloads++, onBlocked: () => blocked++, busy: true),
    );

    expect(find.text('Mencari…'), findsOneWidget);
    await tester.tap(find.text('Mencari…'));
    expect(downloads, 0);
    expect(blocked, 0);
  });
}
