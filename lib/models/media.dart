/// One downloadable stream resolved from a platform.
class DownloadOption {
  DownloadOption({
    required this.label,
    required this.url,
    this.quality,
    this.format,
    this.watermark = false,
    this.size,
  });

  final String label; // "HD · no watermark"
  final String url; // direct media URL
  final String? quality; // hd / sd / mp3 / ...
  final String? format; // MP4 / MP3 / JPG
  final bool watermark;
  final String? size;

  String get ext {
    if (format != null && format!.isNotEmpty) return format!.toLowerCase();
    final u = url.toLowerCase();
    if (u.contains('.mp3')) return 'mp3';
    if (u.contains('.m4a')) return 'm4a';
    if (u.contains('.jpg') || u.contains('.jpeg')) return 'jpg';
    if (u.contains('.png')) return 'png';
    if (u.contains('.webp')) return 'webp';
    return 'mp4';
  }

  bool get isAudio => ext == 'mp3' || ext == 'm4a';
  bool get isImage => ext == 'jpg' || ext == 'jpeg' || ext == 'png' || ext == 'webp';
}

/// The normalised result every provider returns, regardless of source site.
class MediaResult {
  MediaResult({
    required this.platform,
    required this.title,
    required this.downloads,
    this.author,
    this.authorUrl,
    this.thumbnail,
    this.duration,
    this.sourceUrl,
    this.provider = '',
  });

  final String platform;
  final String title;
  final List<DownloadOption> downloads;
  final String? author;
  final String? authorUrl;
  final String? thumbnail;
  final int? duration;
  final String? sourceUrl;
  final String provider;

  String get durationLabel {
    final s = duration ?? 0;
    if (s <= 0) return '';
    final h = s ~/ 3600;
    final m = (s % 3600) ~/ 60;
    final sec = s % 60;
    return h > 0
        ? '$h:${m.toString().padLeft(2, '0')}:${sec.toString().padLeft(2, '0')}'
        : '$m:${sec.toString().padLeft(2, '0')}';
  }
}

/// Picks the stream a batch download should take automatically: the best clean
/// (non-watermark) video, else any clean stream, else whatever exists.
DownloadOption bestOption(MediaResult result) {
  final cleanVideo = result.downloads
      .where((d) => !d.isAudio && !d.isImage && !d.watermark)
      .toList();
  if (cleanVideo.isNotEmpty) return cleanVideo.first;
  final clean = result.downloads.where((d) => !d.watermark).toList();
  if (clean.isNotEmpty) return clean.first;
  return result.downloads.first;
}
