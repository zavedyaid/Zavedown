/// What the user is looking for — the search screen's filter chips.
enum SearchKind {
  video,
  photo,
  audio;

  String get label => switch (this) {
        SearchKind.video => 'Video',
        SearchKind.photo => 'Foto',
        SearchKind.audio => 'Audio',
      };
}

/// Which source the user asked for — the platform chips on the search screen.
/// [all] asks every source that has an anonymous endpoint for the current kind.
enum SearchPlatform {
  all('Semua'),
  tiktok('TikTok'),
  youtube('YouTube'),
  pinterest('Pinterest'),
  photo('Foto'),
  audio('Audio');

  const SearchPlatform(this.label);
  final String label;

  /// Whether a source key (`tiktok`, `youtube`, `pinterest`, `photo`,
  /// `dailymotion`, `audius`) is allowed under this filter.
  bool allows(String key) {
    switch (this) {
      case SearchPlatform.all:
        return true;
      case SearchPlatform.tiktok:
        return key == 'tiktok';
      case SearchPlatform.youtube:
        return key == 'youtube';
      case SearchPlatform.pinterest:
        return key == 'pinterest';
      case SearchPlatform.photo:
        return key == 'photo';
      case SearchPlatform.audio:
        return key == 'audius';
    }
  }

  /// Chips that make sense for [kind]: asking Pinterest for music, or Audius
  /// for photos, only produces an empty list and a confused user.
  static List<SearchPlatform> forKind(SearchKind kind) {
    switch (kind) {
      case SearchKind.video:
        return const [
          SearchPlatform.all,
          SearchPlatform.tiktok,
          SearchPlatform.youtube,
          SearchPlatform.pinterest,
        ];
      case SearchKind.audio:
        return const [SearchPlatform.all, SearchPlatform.audio, SearchPlatform.youtube];
      case SearchKind.photo:
        return const [SearchPlatform.all, SearchPlatform.pinterest, SearchPlatform.photo];
    }
  }
}

/// What one source answered: its hits, or why it could not answer.
///
/// The app is honest about blocked sources instead of showing a silent 0 —
/// TikTok (tikwm) and some engines sit behind Cloudflare, which refuses
/// non-browser clients.
class SearchSourceResult {
  const SearchSourceResult({required this.source, required this.hits, this.error});
  final String source;
  final List<SearchHit> hits;
  final String? error;

  bool get ok => error == null;
}

/// Result of a search: the merged hits plus the per-source outcome.
class SearchOutcome {
  const SearchOutcome({required this.hits, required this.sources});
  final List<SearchHit> hits;
  final List<SearchSourceResult> sources;

  /// `youtube 20 · dailymotion 12 · tiktok diblokir (HTTP 403)` — one line for
  /// the search screen so nothing fails silently.
  String get statusLine => sources
      .map((s) => s.ok ? '${s.source} ${s.hits.length}' : '${s.source} ${s.error}')
      .join('  ·  ');
}

/// One row in the search results. Tapping it either resolves a page URL through
/// the normal engine (video/audio) or opens the picture directly (photo).
class SearchHit {
  const SearchHit({
    required this.platform,
    required this.kind,
    required this.title,
    required this.url,
    this.author,
    this.avatar,
    this.thumb,
    this.directUrl,
    this.duration,
    this.views,
    this.license,
  });

  final String platform; // youtube | openverse | …
  final SearchKind kind;
  final String title;

  /// Page link handed to the resolver (video/audio).
  final String url;

  /// Direct file link (photos), so no resolver is needed.
  final String? directUrl;

  final String? author;
  final String? avatar;
  final String? thumb;
  final Duration? duration;
  final int? views;
  final String? license;

  String get durationLabel {
    final s = duration?.inSeconds ?? 0;
    if (s <= 0) return '';
    final h = s ~/ 3600;
    final m = (s % 3600) ~/ 60;
    final sec = s % 60;
    return h > 0
        ? '$h:${m.toString().padLeft(2, '0')}:${sec.toString().padLeft(2, '0')}'
        : '$m:${sec.toString().padLeft(2, '0')}';
  }
}
