import 'package:desktop_flutter/backend/playback_media_inspector.dart';
import 'package:test/test.dart';

void main() {
  const inspector = PlaybackMediaInspector();

  test('identifiesTransportStreamAndReadsCodecsAndDuration', () {
    final transportStream = List<int>.filled(377, 0);
    transportStream[0] = transportStream[188] = transportStream[376] = 0x47;

    final media = inspector.classifyResponse(
      'application/octet-stream',
      transportStream,
    );

    expect(media.strategy, 'mpegts');
    expect(media.formatName, 'mpegts');
    expect(media.videoCodec, '');
    expect(media.audioCodec, '');
    expect(media.durationMs, 0);
  });

  test('refusesCodecsThatNeedTranscodingAndRecognizesBrowserNativeMp4', () {
    final hevc = inspector.classifyResponse(
      'video/mp4; codecs="hvc1.1.6.L93.B0,mp4a.40.2"',
      const [],
    );
    final mp4 = inspector.classifyResponse(
      'video/mp4; codecs="avc1.640028,mp4a.40.2"',
      const [],
    );

    expect(hevc.strategy, 'unsupported');
    expect(mp4.strategy, 'native');
    expect(hevc.videoCodec, 'hvc1.1.6.l93.b0');
    expect(hevc.audioCodec, 'mp4a.40.2');
  });

  test('identifiesHlsAndRoutesMatroskaToBrowserRemuxer', () {
    expect(
      inspector
          .classifyResponse('application/vnd.apple.mpegurl', const [])
          .strategy,
      'hls',
    );
    const matroska = [0x1a, 0x45, 0xdf, 0xa3];
    expect(
      inspector.classifyResponse('application/octet-stream', matroska).strategy,
      'mkv',
    );
    expect(
      inspector.classifyResponse('video/x-matroska', const []).strategy,
      'mkv',
    );
    expect(
      inspector
          .inferUrlFormatHint('http://provider/episode.mkv?token=abc')!
          .strategy,
      'mkv',
    );
    expect(
      inspector.inferUrlFormatHint('http://provider/movie.avi')!.strategy,
      'unsupported',
    );
    expect(
      inspector.classifyResponse('application/dash+xml', const []).strategy,
      'dash',
    );
  });

  test('stalkerProbeMatchesExistingPortalHeadersAndOnDemandFallback', () {
    const account = PlaybackAccount(
      type: 'STALKER_PORTAL',
      timezone: 'Europe/London',
    );
    const url =
        'http://portal.example/play/movie.php?type=series&mac=00%3A1A%3A79%3A00%3A00%3A01&play_token=abc';

    final headers = inspector.buildProbeHeaders(url, account);

    expect(headers['X-User-Agent'], 'Model: MAG250; Link: WiFi');
    expect(
      headers['Cookie'],
      'mac=00:1A:79:00:00:01; stb_lang=en; timezone=Europe/London;',
    );
    expect(headers['Origin'], 'http://portal.example');
    expect(
      inspector.inferStalkerOnDemandFormat(url, account)!.strategy,
      'mpegts',
    );
  });

  test('extensionHintsIgnoreFileNamesEmbeddedInProviderQueryCommands', () {
    expect(
      inspector.inferUrlFormatHint(
        'http://portal.example/play/movie.php?cmd=ffmpeg%20http://cdn.example/title.mp4',
      ),
      isNull,
    );
  });

  test('coversAllExtensionHintsAndHeaderFallbacks', () {
    expect(inspector.inferUrlFormatHint(null), isNull);
    expect(inspector.inferUrlFormatHint('  '), isNull);
    expect(
      inspector.inferUrlFormatHint('http://p/live?extension=m3u8')!.strategy,
      'hls',
    );
    expect(
      inspector.inferUrlFormatHint('http://p/live?manifest_type=mpd')!.strategy,
      'dash',
    );
    expect(
      inspector.inferUrlFormatHint('http://p/live.m2ts')!.strategy,
      'mpegts',
    );
    expect(
      inspector.inferUrlFormatHint('http://p/live?extension=ts')!.strategy,
      'mpegts',
    );
    expect(
      inspector.inferUrlFormatHint('http://p/movie.m4v')!.strategy,
      'native',
    );
    expect(inspector.inferUrlFormatHint('http://p/movie.mkv')!.strategy, 'mkv');
    expect(
      inspector.inferUrlFormatHint('http://p/movie.wmv')!.strategy,
      'unsupported',
    );

    const account = PlaybackAccount(type: 'STALKER_PORTAL', timezone: '');
    final stalkerHeaders = inspector.buildProbeHeaders(
      'http://portal.example/live/play/1?mac=abc',
      account,
    );
    expect(stalkerHeaders['Cookie'], contains('Europe/London'));
    expect(
      inspector.buildProbeHeaders(
        'http://cdn.example/live',
        null,
      )['User-Agent'],
      'Mozilla/5.0',
    );
    expect(
      inspector.inferStalkerOnDemandFormat(
        'http://cdn.example/movie.mp4',
        null,
      ),
      isNull,
    );
    expect(
      inspector.inferStalkerOnDemandFormat(
        'http://cdn.example/movie.mp4',
        account,
      ),
      isNull,
    );
  });

  test('classifiesSignaturesCodecListsAndUnknownInputs', () {
    expect(
      inspector.classifyResponse('text/plain', '#EXTM3U'.codeUnits).strategy,
      'hls',
    );
    final mp4 = [0, 0, 0, 0, ...'ftyp'.codeUnits];
    expect(
      inspector.classifyResponse('application/octet-stream', mp4).strategy,
      'native',
    );
    expect(
      inspector.classifyResponse('application/octet-stream', [
        0,
        0,
        1,
        0xba,
      ]).strategy,
      'unsupported',
    );
    expect(inspector.classifyResponse(null, null).strategy, 'unknown');
    final codecs = inspector.classifyResponse(
      'video/mp4; codecs=avc1.4d401f,aac.40.2;profile=x',
      mp4,
    );
    expect(codecs.videoCodec, 'avc1.4d401f');
    expect(codecs.audioCodec, 'aac.40.2');
    expect(codecs.strategy, 'native');
  });

  test('inspectUsesProbeResponseAndFallsBackForErrors', () {
    const account = PlaybackAccount(type: 'STALKER_PORTAL');
    var probeCalls = 0;
    final hinted = inspector.inspect(
      'http://cdn/live.m3u8',
      account: account,
      probe: (_) => throw StateError('URL extension hint must avoid probing'),
    );
    expect(hinted!.strategy, 'hls');

    final inspected = inspector.inspect(
      'http://cdn/live',
      account: account,
      probe: (request) {
        probeCalls++;
        expect(request.method, 'GET');
        expect(request.maximumBytes, 2048);
        expect(request.headers['Range'], 'bytes=0-2047');
        return const PlaybackProbeResponse(
          statusCode: 200,
          headers: {
            'Content-Type': ['video/mp4; codecs=avc1.4d401f,aac.40.2'],
          },
          body: [
            0,
            0,
            0,
            0,
            ...[0x66, 0x74, 0x79, 0x70],
          ],
        );
      },
    );
    expect(inspected!.strategy, 'native');
    expect(inspected.videoCodec, 'avc1.4d401f');
    expect(inspected.audioCodec, 'aac.40.2');
    expect(probeCalls, 1);

    final failedResponse = inspector.inspect(
      'http://portal.example/play/movie.php?mac=AA',
      account: account,
      probe: (_) =>
          const PlaybackProbeResponse(statusCode: 500, headers: {}, body: []),
    );
    expect(failedResponse!.strategy, 'mpegts');

    final offline = inspector.inspect(
      'http://cdn/live',
      probe: (_) => throw Exception('offline'),
    );
    expect(offline!.strategy, 'unknown');
  });

  test('inspectAsyncUsesTheBoundedRangeProbeAndClassifiesTheResponse', () async {
    final requests = <PlaybackProbeRequest>[];
    final inspected = await inspector.inspectAsync(
      'https://provider.test/movie',
      probe: (request) async {
        requests.add(request);
        return const PlaybackProbeResponse(
          statusCode: 206,
          headers: {
            'content-type': ['video/mp4; codecs="avc1.4d401f,mp4a.40.2"'],
          },
          body: [0, 0, 0, 0, 0x66, 0x74, 0x79, 0x70],
        );
      },
    );

    expect(requests, hasLength(1));
    expect(requests.single.method, 'GET');
    expect(requests.single.maximumBytes, 2048);
    expect(requests.single.headers['Range'], 'bytes=0-2047');
    expect(inspected!.strategy, 'native');
    expect(inspected.formatName, 'mp4');
    expect(inspected.videoCodec, 'avc1.4d401f');
    expect(inspected.audioCodec, 'mp4a.40.2');
    expect(inspected.durationMs, 0);
  });
}
