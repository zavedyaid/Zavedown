import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zavedown/services/downloader.dart';

/// Server kecil yang mendukung Range, untuk membuktikan unduhan melanjutkan
/// `.part` alih-alih mengulang dari nol.
Future<HttpServer> _server(List<int> body, {bool honorsRange = true}) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((req) async {
    var start = 0;
    final range = req.headers.value('range');
    if (honorsRange && range != null) {
      final m = RegExp(r'bytes=(\d+)-').firstMatch(range);
      if (m != null) start = int.parse(m.group(1)!);
      if (start >= body.length) {
        req.response.statusCode = 416;
        await req.response.close();
        return;
      }
      req.response.statusCode = 206;
      req.response.headers
          .set('content-range', 'bytes $start-${body.length - 1}/${body.length}');
    }
    final slice = body.sublist(start);
    req.response.headers.contentLength = slice.length;
    req.response.add(slice);
    await req.response.close();
  });
  return server;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    // flutter_test memasang HttpClient tiruan yang selalu 400; tes ini butuh
    // server lokal sungguhan.
    HttpOverrides.global = null;
  });

  test('unduhan melanjutkan .part lewat Range', () async {
    final body = List<int>.generate(200, (i) => i % 256);
    final server = await _server(body);
    final dir = await Directory.systemTemp.createTemp('zav-resume');
    final target = File('${dir.path}/media.mp4');
    final part = File('${target.path}.part');
    await part.writeAsBytes(body.sublist(0, 80));

    var last = 0;
    await FileDownloader().fetchTo(
      'http://127.0.0.1:${server.port}/file',
      target,
      onProgress: (p) => last = p.percent,
    );

    expect(await target.readAsBytes(), body);
    expect(await part.exists(), isFalse);
    expect(last, 100);

    await server.close(force: true);
    await dir.delete(recursive: true);
  });

  test('server yang mengabaikan Range mengulang dari nol, bukan korup', () async {
    final body = List<int>.generate(120, (i) => 255 - i % 256);
    final server = await _server(body, honorsRange: false);
    final dir = await Directory.systemTemp.createTemp('zav-norange');
    final target = File('${dir.path}/media.mp4');
    final part = File('${target.path}.part');
    await part.writeAsBytes(body.sublist(0, 50));

    await FileDownloader().fetchTo(
      'http://127.0.0.1:${server.port}/file',
      target,
    );

    expect(await target.readAsBytes(), body);

    await server.close(force: true);
    await dir.delete(recursive: true);
  });
}
