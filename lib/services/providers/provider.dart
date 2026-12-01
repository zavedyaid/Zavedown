import '../../models/media.dart';
import '../platform.dart';

class ResolveError implements Exception {
  ResolveError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// A source that turns a post URL into [MediaResult] downloads.
/// Every provider is tried in order; the first success wins.
abstract class DownloadProvider {
  /// Human name shown as the "via <name>" badge.
  String get name;

  /// Which platforms this provider can attempt.
  bool supports(PlatformKind kind);

  /// Throws [ResolveError] (or any Exception) when it cannot resolve.
  Future<MediaResult> resolve(String url);
}
