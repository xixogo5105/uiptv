// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';

import 'package:desktop_flutter/player/desktop_player_track_controls.dart';

void main() {
  testWidgets('track controls are disabled when no alternate tracks exist', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DesktopPlayerTrackControls(
            tracks: const Tracks(),
            selectedAudioTrack: AudioTrack.auto(),
            selectedSubtitleTrack: SubtitleTrack.auto(),
            audioLabel: 'Audio',
            subtitleLabel: 'Subtitles',
            disabledLabel: 'Disabled',
            audioTrackSelected: (_) {},
            subtitleTrackSelected: (_) {},
          ),
        ),
      ),
    );

    expect(
      tester
          .widget<IconButton>(find.byKey(const ValueKey('audio-track-button')))
          .onPressed,
      isNull,
    );
    expect(
      tester
          .widget<IconButton>(
            find.byKey(const ValueKey('subtitle-track-button')),
          )
          .onPressed,
      isNull,
    );
  });

  testWidgets(
    'audio selector lists real choices and subtitle selector can turn off',
    (tester) async {
      AudioTrack? chosenAudio;
      SubtitleTrack? chosenSubtitle;
      final tracks = Tracks(
        audio: const [
          AudioTrack('auto', null, null),
          AudioTrack('no', null, null),
          AudioTrack('1', 'Main', 'en'),
          AudioTrack('2', 'Commentary', 'en'),
        ],
        subtitle: const [
          SubtitleTrack('auto', null, null),
          SubtitleTrack('no', null, null),
          SubtitleTrack('3', 'English', 'en'),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DesktopPlayerTrackControls(
              tracks: tracks,
              selectedAudioTrack: tracks.audio[2],
              selectedSubtitleTrack: SubtitleTrack.auto(),
              audioLabel: 'Audio',
              subtitleLabel: 'Subtitles',
              disabledLabel: 'Disabled',
              audioTrackSelected: (track) => chosenAudio = track,
              subtitleTrackSelected: (track) => chosenSubtitle = track,
            ),
          ),
        ),
      );

      expect(find.byType(PopupMenuButton<AudioTrack>), findsOneWidget);
      expect(find.byType(PopupMenuButton<SubtitleTrack>), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('audio-track-button')));
      await tester.pumpAndSettle();
      expect(find.text('Main · en'), findsOneWidget);
      expect(find.text('Commentary · en'), findsOneWidget);
      expect(find.text('auto'), findsNothing);
      await tester.tap(
        find.ancestor(
          of: find.text('Commentary · en'),
          matching: find.byWidgetPredicate(
            (widget) => widget is CheckedPopupMenuItem<AudioTrack>,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(chosenAudio?.id, '2');

      await tester.tap(find.byKey(const ValueKey('subtitle-track-button')));
      await tester.pumpAndSettle();
      expect(find.text('Disabled'), findsOneWidget);
      expect(find.text('English · en'), findsOneWidget);
      await tester.tap(
        find.ancestor(
          of: find.text('Disabled'),
          matching: find.byWidgetPredicate(
            (widget) => widget is CheckedPopupMenuItem<SubtitleTrack>,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(chosenSubtitle?.id, 'no');
    },
  );

  test('availability ignores media_kit automatic and disabled sentinels', () {
    expect(
      DesktopPlayerTrackControls.availableAudioTracks(const Tracks()),
      isEmpty,
    );
    expect(
      DesktopPlayerTrackControls.availableSubtitleTracks(const Tracks()),
      isEmpty,
    );
  });
}
