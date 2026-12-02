import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../core/theme.dart';
import '../core/ui.dart';

/// What the browse screen hands back when the user taps a video: the real
/// TikTok link (plus the card's caption when the page exposes one).
class TikTokPick {
  const TikTokPick({required this.url, this.title});

  final String url;
  final String? title;
}

/// TikTok search inside the app.
///
/// Why a WebView instead of an HTTP call: tikwm and TikTok's own web API both
/// sit behind a JavaScript challenge / request signing — a plain Dart request
/// gets `Just a moment…` from Cloudflare every time, on every network (a real
/// browser passes, headless and `http` clients do not). Rendering TikTok's own
/// search page is the only source that answers without a login or an API key,
/// so the results are the actual ones users see in TikTok, not scraped SEO
/// leftovers from a search engine.
///
/// Tapping a video never opens TikTok's player: the link is captured (click
/// hook + navigation request) and returned to the caller, which resolves it
/// with the normal download engine.
class TikTokBrowseScreen extends StatefulWidget {
  const TikTokBrowseScreen({super.key, required this.query});

  final String query;

  /// The search page for [query], exactly as tiktok.com builds it.
  static Uri searchUri(String query) =>
      Uri.https('www.tiktok.com', '/search', {'q': query});

  static final _video = RegExp(
    r'^https?://(?:www\.|m\.)?tiktok\.com/(?:@[A-Za-z0-9_.]+/)?(?:video|photo)/\d{6,}',
    caseSensitive: false,
  );
  // Share links (`vm.tiktok.com/ZMabc/`) need a redirect to know the video, but
  // the engine can resolve them, so they count as a pick too.
  static final _short = RegExp(
    r'^https?://(?:vm|vt)\.tiktok\.com/[A-Za-z0-9]+',
    caseSensitive: false,
  );

  /// Whether [url] points at one TikTok post (video or photo carousel).
  static bool isVideoUrl(String url) =>
      _video.hasMatch(url) || _short.hasMatch(url);

  @override
  State<TikTokBrowseScreen> createState() => _TikTokBrowseScreenState();
}

class _TikTokBrowseScreenState extends State<TikTokBrowseScreen> {
  static const _channel = 'ZaveDownTikTok';

  late final WebViewController _web;
  int _progress = 0;
  String? _error;
  bool _picked = false;

  @override
  void initState() {
    super.initState();
    final dark =
        WidgetsBinding.instance.platformDispatcher.platformBrightness ==
        Brightness.dark;
    _web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(dark ? ZavColors.darkBg : ZavColors.paper)
      ..addJavaScriptChannel(_channel, onMessageReceived: _onMessage)
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (value) {
            if (mounted && value != _progress) {
              setState(() => _progress = value);
            }
          },
          onPageFinished: (_) => _hook(),
          // TikTok is a single-page app: most taps change the URL through
          // pushState, which never reaches onNavigationRequest.
          onUrlChange: (change) {
            final url = change.url;
            if (url != null) _pick(url);
          },
          onNavigationRequest: (request) {
            if (TikTokBrowseScreen.isVideoUrl(request.url)) {
              _pick(request.url);
              return NavigationDecision.prevent;
            }
            return NavigationDecision.navigate;
          },
          onWebResourceError: (error) {
            if (mounted && (error.isForMainFrame ?? false)) {
              setState(() => _error = error.description);
            }
          },
        ),
      )
      ..loadRequest(TikTokBrowseScreen.searchUri(widget.query));
  }

  /// Runs a capture-phase click hook so a tap on a result card is caught before
  /// TikTok's router opens its own player, even without a full page load.
  static const _hookJs = r'''
(function () {
  if (window.__zavHook) return;
  window.__zavHook = true;
  var re = /tiktok\.com\/(?:@[A-Za-z0-9_.]+\/)?(?:video|photo)\/\d{6,}/;
  function send(a) {
    var href = a && (a.href || a.getAttribute('href') || '');
    if (!href || !re.test(href)) return false;
    var title = '';
    try {
      title = (a.innerText || '').trim();
      if (!title) {
        var img = a.querySelector('img');
        title = (img && (img.getAttribute('alt') || '')) || '';
      }
    } catch (e) {}
    try {
      $CHANNEL$.postMessage(JSON.stringify({url: href, title: title.slice(0, 160)}));
    } catch (e) {}
    return true;
  }
  document.addEventListener('click', function (e) {
    var el = e.target;
    while (el && el.tagName) {
      if (el.tagName === 'A') {
        if (send(el)) {
          e.preventDefault();
          e.stopPropagation();
          return;
        }
        break;
      }
      el = el.parentElement;
    }
  }, true);
})();
''';

  Future<void> _hook() async {
    if (_picked) return;
    try {
      await _web.runJavaScript(_hookJs.replaceAll(r'$CHANNEL$', _channel));
      if (mounted) setState(() => _error = null);
    } catch (_) {}
  }

  void _pick(String url) {
    if (_picked || !TikTokBrowseScreen.isVideoUrl(url) || !mounted) return;
    _picked = true;
    Navigator.of(context).pop(TikTokPick(url: url));
  }

  void _onMessage(JavaScriptMessage message) {
    // The hook sends JSON: parsing it (instead of regexing the raw text) keeps
    // captions with quotes or accents intact — JSON.stringify escapes them.
    Object? data;
    try {
      data = jsonDecode(message.message);
    } catch (_) {
      return;
    }
    if (data is! Map) return;
    final url = data['url'];
    if (url is! String || !TikTokBrowseScreen.isVideoUrl(url)) return;
    if (_picked || !mounted) return;
    _picked = true;
    final rawTitle = data['title'];
    final title = rawTitle is String ? rawTitle.trim() : '';
    Navigator.of(context).pop(
      TikTokPick(url: url, title: title.isEmpty ? null : title),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final line = dark ? ZavColors.darkInk : ZavColors.ink;
    // Back inside the browser should step through TikTok's history first: a
    // video page pushed with pushState has no route of its own, so popping the
    // screen immediately would throw the user's whole session away.
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        // Grab the navigator before the gap so no BuildContext is touched
        // asynchronously.
        final nav = Navigator.of(context);
        if (await _web.canGoBack()) {
          await _web.goBack();
          return;
        }
        if (mounted) nav.pop();
      },
      child: Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              NeoHeader(
                title: 'TikTok · ${widget.query}',
                showLogo: false,
                actions: [
                  IconSquare(
                    icon: Icons.close,
                    onTap: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 8,
                ),
                color: dark ? ZavColors.darkMuted : ZavColors.muted,
                child: Text(
                  'Ketuk video mana pun = langsung diunduh ZaveDown. '
                  'Scroll seperti biasa di TikTok.',
                  style: TextStyle(
                    fontFamily: 'DMMono',
                    fontSize: 9.5,
                    height: 1.4,
                    color: line,
                  ),
                ),
              ),
              if (_progress < 100)
                LinearProgressIndicator(
                  value: _progress / 100,
                  minHeight: 2,
                  backgroundColor: Colors.transparent,
                  color: ZavColors.accent,
                ),
              Expanded(
                child: _error == null
                    ? WebViewWidget(controller: _web)
                    : _errorView(dark, line),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Opens the same search in the phone's browser — the way out when the
  /// WebView itself is blocked (no storage, no JS, an old WebView build).
  Future<void> _openInBrowser() async {
    try {
      final ok = await launchUrl(
        TikTokBrowseScreen.searchUri(widget.query),
        mode: LaunchMode.externalApplication,
      );
      if (!ok && mounted) zavToast(context, 'Tidak ada browser untuk link ini');
    } catch (e) {
      if (mounted) zavToast(context, 'Tidak bisa membuka browser: $e');
    }
  }

  Widget _errorView(bool dark, Color line) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              'TikTok tidak bisa dibuka di sini.',
              textAlign: TextAlign.center,
              style: TextStyle(fontFamily: 'Anton', fontSize: 16, color: line),
            ),
            const SizedBox(height: 8),
            Text(
              _error ?? 'jaringan menolak halaman TikTok',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'DMMono',
                fontSize: 10.5,
                height: 1.5,
                color: dark ? const Color(0xFFB4B4B8) : ZavColors.mutedFg,
              ),
            ),
            const SizedBox(height: 16),
            NeoButton(
              label: 'Coba lagi',
              icon: Icons.refresh,
              filled: true,
              onTap: () {
                setState(() {
                  _error = null;
                  _progress = 0;
                });
                _web.loadRequest(TikTokBrowseScreen.searchUri(widget.query));
              },
            ),
            const SizedBox(height: 10),
            // Not a dead end: the same search in Chrome, where the user can
            // copy the video link and paste it on Beranda.
            NeoButton(
              label: 'Buka di browser · salin link',
              icon: Icons.open_in_new,
              small: true,
              onTap: _openInBrowser,
            ),
          ],
        ),
      ),
    );
  }
}
