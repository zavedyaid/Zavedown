import 'dart:convert';

import 'package:http/http.dart' as http;

/// A realistic mobile-browser UA. Most downloader sites (and api.zavedya.id's
/// own user-agent gate) reject default client UAs.
const kBrowserUA =
    'Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36';

const kAppUA = 'ZaveDown/1.0 (Android)';

class HttpError implements Exception {
  HttpError(this.message, [this.status]);
  final String message;
  final int? status;
  @override
  String toString() => message;
}

final http.Client httpClient = http.Client();

Map<String, String> browserHeaders({Map<String, String>? extra, String? referer}) => {
      'User-Agent': kBrowserUA,
      'Accept': 'text/html,application/xhtml+xml,application/json;q=0.9,*/*;q=0.8',
      'Accept-Language': 'en-US,en;q=0.9,id;q=0.8',
      if (referer != null) 'Referer': referer,
      ...?extra,
    };

Future<http.Response> getUrl(
  String url, {
  Map<String, String>? headers,
  Duration timeout = const Duration(seconds: 25),
}) async {
  try {
    final res = await httpClient
        .get(Uri.parse(url), headers: headers ?? browserHeaders())
        .timeout(timeout);
    return res;
  } on Exception catch (e) {
    throw HttpError('Gagal konek: ${e.toString().split(':').last.trim()}');
  }
}

Future<http.Response> postForm(
  String url,
  Map<String, String> body, {
  Map<String, String>? headers,
  Duration timeout = const Duration(seconds: 25),
}) async {
  try {
    return await httpClient
        .post(Uri.parse(url),
            headers: headers ??
                browserHeaders(extra: {
                  'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
                }),
            body: body)
        .timeout(timeout);
  } on Exception catch (e) {
    throw HttpError('Gagal konek: ${e.toString().split(':').last.trim()}');
  }
}

Future<Map<String, dynamic>> getJson(
  String url, {
  Map<String, String>? headers,
  Duration timeout = const Duration(seconds: 25),
}) async {
  final res = await getUrl(url, headers: headers, timeout: timeout);
  if (res.statusCode < 200 || res.statusCode >= 300) {
    throw HttpError('Server balas ${res.statusCode}', res.statusCode);
  }
  try {
    return jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
  } catch (_) {
    throw HttpError('Balasan bukan JSON yang valid');
  }
}

/// POST a JSON body and decode a JSON response. Used by the Zavedya-API
/// fallback, whose routes require the parameters in the BODY, not the query.
Future<Map<String, dynamic>> postJson(
  String url,
  Map<String, dynamic> body, {
  Map<String, String>? headers,
  Duration timeout = const Duration(seconds: 45),
}) async {
  try {
    final res = await httpClient
        .post(
          Uri.parse(url),
          headers: headers ??
              browserHeaders(extra: {
                'Content-Type': 'application/json',
                'Accept': 'application/json',
              }),
          body: jsonEncode(body),
        )
        .timeout(timeout);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw HttpError('Server balas ${res.statusCode}', res.statusCode);
    }
    return jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
  } on HttpError {
    rethrow;
  } on Exception catch (e) {
    throw HttpError('Gagal konek: ${e.toString().split(':').last.trim()}');
  }
}
