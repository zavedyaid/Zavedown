import 'package:flutter/material.dart';

import '../core/anim.dart';
import '../core/theme.dart';
import '../core/ui.dart';
import '../models/media.dart';
import '../models/search.dart';
import '../services/config.dart';
import '../services/download_manager.dart';
import '../services/engine.dart';
import '../services/search.dart';
import '../services/updater.dart';
import 'result_screen.dart';
import 'update_screen.dart';

/// Search for a video, a photo or an audio track across the supported sources,
/// then hand the hit to the same resolver / result screen as a pasted link.
class SearchScreen extends StatefulWidget {
  const SearchScreen({
    super.key,
    required this.config,
    required this.engine,
    required this.manager,
  });

  final AppConfig config;
  final DownloadEngine engine;
  final DownloadManager manager;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _controller = TextEditingController();
  final _search = const MediaSearch();

  SearchKind _kind = SearchKind.video;
  bool _busy = false;
  bool _opening = false;
  String? _error;
  List<SearchHit> _hits = const [];

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _run([SearchKind? kind]) async {
    final q = _controller.text.trim();
    if (q.isEmpty) {
      zavToast(context, 'Ketik kata kuncinya dulu');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
      _kind = kind ?? _kind;
    });
    try {
      final hits = await _search.search(q, _kind);
      if (!mounted) return;
      setState(() {
        _hits = hits;
        _busy = false;
        if (hits.isEmpty) _error = 'Tidak ada hasil untuk "$q"';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _hits = const [];
        _error = e.toString();
      });
    }
  }

  Future<void> _open(SearchHit hit) async {
    if (_opening) return;
    if (presentGate()) {
      await checkAndPromptUpdate(context, widget.config);
      return;
    }
    setState(() => _opening = true);
    try {
      MediaResult result;
      final direct = hit.directUrl;
      if (direct != null && direct.isNotEmpty) {
        // Audio (Audius) and photos (Openverse) download straight from the hit.
        final isAudio = hit.kind == SearchKind.audio;
        final isImage = hit.kind == SearchKind.photo;
        final format = isAudio
            ? 'MP3'
            : (direct.toLowerCase().contains('.png') ? 'PNG' : 'JPG');
        result = MediaResult(
          platform: isAudio ? 'audius' : 'photo',
          title: hit.title,
          author: hit.author,
          authorAvatar: hit.avatar,
          thumbnail: hit.thumb,
          sourceUrl: hit.url,
          provider: hit.platform,
          slides: isImage ? [direct] : const [],
          downloads: [
            DownloadOption(
              label: isAudio ? 'Audio · MP3' : 'Foto · $format',
              url: direct,
              quality: isAudio ? 'mp3' : 'image',
              format: format,
            ),
          ],
        );
      } else {
        result = await widget.engine.resolve(hit.url);
      }
      if (!mounted) return;
      await Navigator.of(context).push(zavRoute(ResultScreen(
        result: result,
        config: widget.config,
        manager: widget.manager,
      )));
    } catch (e) {
      if (mounted) zavToast(context, e.toString());
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  bool presentGate() => updateGate.value != null;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final line = dark ? ZavColors.darkInk : ZavColors.ink;

    return Scaffold(
      body: Stack(
        children: [
          DotBackground(
            child: SafeArea(
              child: Column(
                children: [
                  NeoHeader(
                    title: 'Cari',
                    actions: [
                      IconSquare(
                        icon: Icons.close,
                        onTap: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(16, 18, 16, 40),
                      children: [
                        NeoCard(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              TextField(
                                controller: _controller,
                                textInputAction: TextInputAction.search,
                                onSubmitted: (_) => _run(),
                                style: const TextStyle(
                                    fontFamily: 'DMMono', fontSize: 13),
                                decoration: const InputDecoration(
                                  hintText: 'Kata kunci — misal "kucing lucu"',
                                ),
                              ),
                              const SizedBox(height: 12),
                              Row(
                                children: [
                                  for (final kind in SearchKind.values) ...[
                                    Expanded(
                                      child: _kindChip(kind, line),
                                    ),
                                    if (kind != SearchKind.values.last)
                                      const SizedBox(width: 8),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 12),
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      _kind == SearchKind.photo
                                          ? 'Foto Wikimedia + Openverse'
                                          : _kind == SearchKind.audio
                                              ? 'Audio Audius + YouTube'
                                              : 'TikTok + YouTube',
                                      style: TextStyle(
                                          fontFamily: 'DMMono',
                                          fontSize: 9.5,
                                          color: dark
                                              ? const Color(0xFFB4B4B8)
                                              : ZavColors.mutedFg),
                                    ),
                                  ),
                                  DownloadGateButton(
                                    busy: _busy,
                                    onDownload: _run,
                                    onBlocked: () =>
                                        checkAndPromptUpdate(context, widget.config),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        if (_busy) ...[
                          const SizedBox(height: 22),
                          const ZavLoader(label: 'Mencari…'),
                        ],
                        if (_error != null) ...[
                          const SizedBox(height: 18),
                          Text(_error!,
                              style: const TextStyle(
                                  fontFamily: 'DMMono',
                                  fontSize: 11.5,
                                  height: 1.5,
                                  color: ZavColors.accent)),
                        ],
                        if (_hits.isNotEmpty) ...[
                          const SizedBox(height: 20),
                          Text(
                            '${_hits.length} HASIL · ${_kind.label.toUpperCase()}',
                            style: TextStyle(
                                fontFamily: 'Anton',
                                fontSize: 14,
                                letterSpacing: 0.5,
                                color: line),
                          ),
                          const SizedBox(height: 10),
                          for (final hit in _hits)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: _hitCard(hit, dark),
                            ),
                          const SizedBox(height: 6),
                          Text(
                            _kind == SearchKind.photo
                                ? 'Sumber: Wikimedia Commons + Openverse — '
                                    'lisensi tiap foto ada di kartunya.'
                                : _kind == SearchKind.audio
                                    ? 'Sumber: Audius + YouTube. Instagram & '
                                        'Pinterest belum bisa dicari tanpa login — '
                                        'tempel link-nya di Beranda.'
                                    : 'Sumber: TikTok (kalau jaringanmu lolos) + '
                                        'YouTube. Instagram & Pinterest: tempel '
                                        'link di Beranda.',
                            style: TextStyle(
                                fontFamily: 'DMMono',
                                fontSize: 9.5,
                                height: 1.5,
                                color: dark
                                    ? const Color(0xFFB4B4B8)
                                    : ZavColors.mutedFg),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_opening) const LoadingOverlay(label: 'Membuka hasil'),
        ],
      ),
    );
  }

  Widget _kindChip(SearchKind kind, Color line) {
    final selected = _kind == kind;
    return GestureDetector(
      onTap: () => _run(kind),
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? ZavColors.accent : Colors.transparent,
          border: Border.all(color: line, width: 2),
        ),
        child: Text(
          kind.label.toUpperCase(),
          style: TextStyle(
            fontFamily: 'DMMono',
            fontSize: 11,
            fontWeight: FontWeight.w500,
            letterSpacing: 0.4,
            color: selected ? Colors.white : line,
          ),
        ),
      ),
    );
  }

  Widget _hitCard(SearchHit hit, bool dark) {
    final line = dark ? ZavColors.darkInk : ZavColors.ink;
    final sub = dark ? const Color(0xFFB4B4B8) : ZavColors.mutedFg;
    final thumb = hit.thumb ?? hit.directUrl;
    return NeoCard(
      padding: const EdgeInsets.all(10),
      offset: ZavTheme.shadowBtn,
      onTap: () => _open(hit),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 96,
            height: 64,
            child: thumb == null
                ? Container(color: dark ? ZavColors.darkMuted : ZavColors.muted)
                : Image.network(thumb,
                    fit: BoxFit.cover,
                    errorBuilder: (_, e, s) =>
                        Container(color: dark ? ZavColors.darkMuted : ZavColors.muted)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  hit.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontFamily: 'DMMono',
                      fontSize: 11.5,
                      height: 1.4,
                      fontWeight: FontWeight.w500,
                      color: line),
                ),
                const SizedBox(height: 4),
                Text(
                  [
                    hit.author ?? hit.platform,
                    if (hit.durationLabel.isNotEmpty) hit.durationLabel,
                    if (hit.views != null && hit.views! > 0) '${formatCount(hit.views)} views',
                    if (hit.license != null) hit.license!.toUpperCase(),
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontFamily: 'DMMono', fontSize: 9.5, color: sub),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Icon(Icons.chevron_right, size: 18, color: line),
        ],
      ),
    );
  }
}
