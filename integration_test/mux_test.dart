// Device-only check of the on-device remux path (video-only stream + audio
// track -> one MP4 with sound), because it needs Android's MediaMuxer:
//
//   flutter test integration_test/mux_test.dart -d <device> \
//     --dart-define=MUX_VIDEO=<video-only mp4 url> \
//     --dart-define=MUX_AUDIO=<m4a url>
//
// `dart run tool/probe_platforms.dart <youtube link>` prints that pair: any
// option labelled "gabung suara" carries both. YouTube URLs are short-lived and
// IP-bound, so they are passed in instead of committed; without the defines the
// test is skipped.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:zavedown/models/media.dart';
import 'package:zavedown/services/downloader.dart';

const _video = String.fromEnvironment('MUX_VIDEO');
const _audio = String.fromEnvironment('MUX_AUDIO');

/// Total bytes of both source streams. A file noticeably smaller means one
/// download was cut short (a half video still muxes "fine", just silently).
const _sourceBytes = int.fromEnvironment('MUX_BYTES');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'downloads video+audio and remuxes them into one mp4',
    (tester) async {
      final option = DownloadOption(
        label: 'Video 480p · gabung suara',
        url: _video,
        quality: 'mux-test',
        format: 'MP4',
        audioUrl: _audio,
        audioFormat: 'M4A',
      );
      final result = MediaResult(
        platform: 'youtube',
        title: 'mux test',
        downloads: [option],
      );

      final stages = <String>[];
      final file = await FileDownloader().download(
        option,
        result,
        onStage: (s) {
          stages.add(s);
          print('STAGE: $s');
        },
        onProgress: (p) => print('PROGRESS: ${p.received} / ${p.total}'),
      );
      final size = await file.length();
      print('RESULT_PATH: ${file.path}');
      print('RESULT_SIZE: $size');
      print('RESULT_STAGES: $stages');

      // MediaMuxer writes the moov atom at the END, so read the tail: an avc1
      // video entry plus an mp4a audio entry means both tracks made it.
      final tailLen = size < 1048576 ? size : 1048576;
      final tail =
          await file.openRead(size - tailLen, size).expand((b) => b).toList();
      final ascii = String.fromCharCodes(tail);
      print('RESULT_TRACKS: video=${ascii.contains('avc1')} '
          'audio=${ascii.contains('mp4a')}');

      expect(stages, contains('Menggabung suara'));
      expect(size, greaterThan(1024));
      expect(ascii.contains('avc1'), isTrue, reason: 'track video hilang');
      expect(ascii.contains('mp4a'), isTrue, reason: 'track audio hilang');
      if (_sourceBytes > 0) {
        // Both streams must be in there whole, not just the first few MB.
        expect(size, greaterThan((_sourceBytes * 0.95).round()),
            reason: 'hasil gabung lebih kecil dari sumber — unduhan terpotong');
      }
      // A dropped audio track leaves a "-audio" sidecar behind instead.
      expect(
        File('${file.parent.path}/mux test-mux-test-audio.m4a').existsSync(),
        isFalse,
        reason: 'audio harus tergabung, bukan file terpisah',
      );
    },
    skip: _video.isEmpty || _audio.isEmpty,
    timeout: const Timeout(Duration(minutes: 15)),
  );
}
