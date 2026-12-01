import '../models/media.dart';
import 'platform.dart';
import 'providers/fxtwitter.dart';
import 'providers/provider.dart';
import 'providers/snaptik.dart';
import 'providers/ssstik.dart';
import 'providers/tikwm.dart';

/// Runs the on-device scraper chain for a link. Everything happens on the
/// phone — there is no server in the loop. The first provider that resolves
/// wins; if none supports the platform the link is reported as unsupported.
class DownloadEngine {
  const DownloadEngine();

  static final List<DownloadProvider> _scrapers = [
    TikwmProvider(),
    SnaptikProvider(),
    SsstikProvider(),
    FxTwitterProvider(),
  ];

  /// Platforms at least one scraper can attempt.
  static bool supportsKind(PlatformKind kind) =>
      _scrapers.any((p) => p.supports(kind));

  Future<MediaResult> resolve(String url) async {
    final kind = detectPlatform(url);
    final chain = _scrapers.where((p) => p.supports(kind)).toList();

    if (chain.isEmpty) {
      throw ResolveError(
        'Platform ${platformLabel(kind)} belum didukung. ZaveDown pakai scraper '
        'langsung di HP (tanpa server) — saat ini jalan untuk TikTok dan '
        'Twitter/X.',
      );
    }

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
