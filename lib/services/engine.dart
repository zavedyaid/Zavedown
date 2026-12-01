import '../models/media.dart';
import 'platform.dart';
import 'providers/facebook.dart';
import 'providers/fxtwitter.dart';
import 'providers/instagram.dart';
import 'providers/pinterest.dart';
import 'providers/provider.dart';
import 'providers/snaptik.dart';
import 'providers/ssstik.dart';
import 'providers/tikwm.dart';
import 'providers/youtube.dart';
import 'providers/zavedya.dart';

/// Resolves a link into downloadable media.
///
/// Primary path: the Zavedya API (`api.zavedya.id`) — a single authenticated
/// call covers every platform. If the API is unreachable or errors, the
/// on-device scrapers are tried as a silent fallback, so a server hiccup never
/// leaves the user without a download.
class DownloadEngine {
  const DownloadEngine();

  static final List<DownloadProvider> _chain = [
    ZavedyaApiProvider(),
    TikwmProvider(),
    SnaptikProvider(),
    SsstikProvider(),
    FxTwitterProvider(),
    YoutubeProvider(),
    FacebookProvider(),
    InstagramProvider(),
    PinterestProvider(),
  ];

  /// Platforms the engine can attempt. The API covers everything, so any link
  /// is worth a try.
  static bool supportsKind(PlatformKind kind) => true;

  Future<MediaResult> resolve(String url) async {
    final kind = detectPlatform(url);
    final chain = _chain.where((p) => p.supports(kind)).toList();

    final errors = <String>[];
    for (final provider in chain) {
      try {
        return await provider.resolve(url);
      } catch (e) {
        errors.add('${provider.name}: $e');
      }
    }
    throw ResolveError(errors.join('\n'));
  }
}
