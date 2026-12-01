import 'package:desktop_flutter/player/desktop_player_stream_info.dart';
import 'package:test/test.dart';

void main() {
  test('normalize_mapsKnownResolutionsWithinTolerance', () {
    for (final (width, height, label) in [
      (1288, 718, '720p'),
      (1920, 1080, '1080p'),
      (2550, 1440, '2K'),
      (3840, 2160, '4K UHD'),
      (7680, 4320, '8K UHD'),
    ]) {
      expect(
        DesktopPlayerStreamInfo.build(
          width: width,
          height: height,
          frameRate: null,
          videoCodec: '',
          audioCodec: '',
        ),
        label,
        reason: '${width}x$height',
      );
    }
  });

  test('codecAliasesPreserveSpecificLabels', () {
    expect(DesktopPlayerStreamInfo.normalizeCodec('mp4v'), 'MPEG-4');
    expect(DesktopPlayerStreamInfo.normalizeCodec('av01'), 'AV1');
    expect(DesktopPlayerStreamInfo.normalizeCodec('eac3'), 'E-AC-3');
    expect(DesktopPlayerStreamInfo.normalizeCodec('ac3'), 'AC-3');
  });
}
