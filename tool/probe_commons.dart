// Debug: hit the Wikimedia Commons endpoint exactly like MediaSearch does.
import 'dart:convert';
import 'package:zavedown/services/http_client.dart';

Future<void> main() async {
  final url = 'https://commons.wikimedia.org/w/api.php?action=query&generator=search'
      '&gsrsearch=${Uri.encodeQueryComponent('filetype:bitmap kucing')}'
      '&gsrnamespace=6&gsrlimit=5'
      '&prop=imageinfo&iiprop=url%7Cextmetadata&iiurlwidth=800&format=json';
  try {
    final res = await getUrl(url,
        headers: browserHeaders(extra: {'Accept': 'application/json'}));
    print('status=${res.statusCode} bytes=${res.bodyBytes.length}');
    final body = utf8.decode(res.bodyBytes);
    print(body.replaceAll(RegExp(r'\s+'), ' ').substring(0, 320));
    final json = jsonDecode(body) as Map<String, dynamic>;
    final pages = (json['query'] as Map?)?['pages'];
    print('pages type=${pages.runtimeType} count=${(pages as Map?)?.length}');
  } catch (e) {
    print('ERR $e');
  }
}
