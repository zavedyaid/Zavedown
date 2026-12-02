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
