import 'package:flutter_test/flutter_test.dart';

import 'package:desktop_flutter/player/desktop_player_stream_info.dart';

void main() {
  test('stream details use JavaFX resolution and codec labels', () {
    expect(
      DesktopPlayerStreamInfo.build(
        width: 1920,
        height: 1080,
        frameRate: null,
        videoCodec: 'avc1.640028',
        audioCodec: 'aac',
      ),
      '1080p AVC AAC',
    );
    expect(
      DesktopPlayerStreamInfo.build(
        width: 3840,
        height: 2160,
        frameRate: null,
        videoCodec: 'hevc',
        audioCodec: 'mp4a',
      ),
      '4K UHD HEVC MP4A',
    );
    expect(
      DesktopPlayerStreamInfo.build(
        width: 640,
        height: 480,
        frameRate: null,
        videoCodec: '',
        audioCodec: '',
      ),
      '640x480',
    );
  });

  test('stream details append the reported frame rate to the resolution', () {
    expect(
      DesktopPlayerStreamInfo.build(
        width: 3840,
        height: 2160,
        frameRate: 60,
        videoCodec: 'hevc',
        audioCodec: 'aac',
        decoderMode: 'HW',
      ),
      '4K UHD 60FPS HEVC AAC HW',
    );
    expect(
      DesktopPlayerStreamInfo.build(
        width: 1280,
        height: 720,
        frameRate: 59.94,
        videoCodec: '',
        audioCodec: '',
      ),
      '720p 59.94FPS',
    );
    expect(
      DesktopPlayerStreamInfo.build(
        width: 1920,
        height: 1080,
        frameRate: 25,
        videoCodec: 'avc',
        audioCodec: 'aac',
        decoderMode: 'SW',
      ),
      '1080p 25FPS AVC AAC SW',
    );
    expect(
      DesktopPlayerStreamInfo.build(
        width: 1280,
        height: 720,
        frameRate: double.nan,
        videoCodec: '',
        audioCodec: '',
      ),
      '720p',
    );
  });

  test('guide summary shows only the current programme and local times', () {
    final start = DateTime(2026, 11, 27, 18, 30).millisecondsSinceEpoch;
    final stop = DateTime(2026, 11, 27, 19).millisecondsSinceEpoch;

    expect(
      DesktopPlayerStreamInfo.guideSummary({
        'now': {'title': 'Tonight', 'start': start, 'stop': stop},
        'next': {'title': 'Later', 'start': stop, 'stop': stop + 1800000},
      }),
      '18:30–19:00 Tonight',
    );
    expect(DesktopPlayerStreamInfo.guideSummary(null), isEmpty);
  });

  test('programme timestamps accept epoch seconds and milliseconds', () {
    final milliseconds = DateTime.utc(2026, 11, 28, 22).millisecondsSinceEpoch;
    final local = DateTime.fromMillisecondsSinceEpoch(milliseconds).toLocal();

    expect(DesktopPlayerStreamInfo.parseProgrammeTime(milliseconds), local);
    expect(
      DesktopPlayerStreamInfo.parseProgrammeTime(milliseconds.toString()),
      local,
    );
    expect(
      DesktopPlayerStreamInfo.parseProgrammeTime(milliseconds ~/ 1000),
      local,
    );
  });
}
