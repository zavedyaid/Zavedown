import '../models/media.dart';
import 'platform.dart';
import 'providers/facebook.dart';
import 'providers/fxtwitter.dart';
import 'providers/instagram.dart';
import 'providers/invidious.dart';
import 'providers/pinterest.dart';
import 'providers/provider.dart';
import 'providers/scrape.dart';
import 'providers/snaptik.dart';
import 'providers/ssstik.dart';
import 'providers/tikwm.dart';
import 'providers/youtube.dart';

/// Resolves a link into downloadable media.
///
/// Nothing goes through `api.zavedya.id` any more: every provider calls the
/// scraped upstream it wraps straight from the phone (siputzx for
/// TikTok/IG/X/Facebook, the Invidious instance for YouTube, the platforms'
/// own endpoints for the rest). The first provider that answers wins, so one
/// source being down never leaves the user without a download.
class DownloadEngine {
  const DownloadEngine();

  static final List<DownloadProvider> _chain = [
    YoutubeProvider(),
    InvidiousProvider(),
    TikwmProvider(),
    ScrapeApiProvider(),
    FxTwitterProvider(),
    FacebookProvider(),
    InstagramProvider(),
    PinterestProvider(),
    SnaptikProvider(),
    SsstikProvider(),
  ];

  /// Every platform has at least one provider in the chain, so any link is
  /// worth a try.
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
