import '../models/media.dart';
import 'config.dart';
import 'platform.dart';
import 'providers/api_fallback.dart';
import 'providers/fxtwitter.dart';
import 'providers/provider.dart';
import 'providers/ssstik.dart';
import 'providers/tikwm.dart';

/// Runs the provider chain for a link: on-device scrapers first, then the
/// configured server fallback. The first provider that resolves wins.
class DownloadEngine {
  DownloadEngine(this.config);

  final AppConfig config;

  static final List<DownloadProvider> _scrapers = [
    SsstikProvider(),
    TikwmProvider(),
    FxTwitterProvider(),
  ];

  Future<MediaResult> resolve(String url) async {
    final kind = detectPlatform(url);
    final chain = <DownloadProvider>[
      ..._scrapers.where((p) => p.supports(kind)),
      if (config.apiEnabled) ApiFallbackProvider(config.apiBase, config.apiKey),
    ];

    final errors = <String>[];
    for (final provider in chain) {
      try {
        return await provider.resolve(url);
      } catch (e) {
        errors.add('${provider.name}: $e');
      }
    }
    throw ResolveError(
      errors.isEmpty ? 'Tidak ada sumber yang bisa dipakai' : errors.join('\n'),
    );
  }
}
